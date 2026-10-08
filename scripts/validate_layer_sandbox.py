"""On-device native extraction and missing/update simulation in an isolated Root directory."""
import json,shlex,tempfile,uuid,zipfile,hashlib
from pathlib import Path
from validate_release import Device
from release_spec import ROOT
WORK=ROOT/'local/layer-v0.9.0';SOURCE='libVkLayer_GLES_RenderDoc.so'
def main():
 d=Device();base='/data/local/tmp/parasite-layer-sandbox-'+uuid.uuid4().hex
 report={'checks':[],'complete':False,'sandbox':base};tool='/data/adb/modules/parasite/bin/rdoc-layer'
 original=json.loads(d.run('layer','scan').stdout)['candidates'][0];sourcehash=d.hash(original['input']);bundledhash=d.hash('/data/adb/modules/parasite/tools/'+SOURCE)
 def publish():(WORK/'sandbox-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 def check(name,value,detail=None):
  report['checks'].append({'check':name,'passed':bool(value),'detail':detail});publish();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,(name,detail)
 def native(*args):return d.root(tool+' '+' '.join(map(shlex.quote,args)),check=False)
 def run(command):return d.root('sh '+base+'/harness.sh '+command,check=False)
 try:
  d.root('test ! -e '+base+' && mkdir -p '+base+'/state '+base+'/external/lib/arm64 && chmod 777 '+base)
  d.root('cp '+shlex.quote(original['input'])+' '+base+'/external/lib/arm64/'+SOURCE)
  helper=(ROOT/'module/bin/rdoc-layer.sh').read_text(encoding='utf8');d.write(base+'/layer.sh',helper)
  harness='''#!/system/bin/sh
BASE=__BASE__
DATADIR=$BASE/state;CONF=$DATADIR/config.sh;MODDIR=/data/adb/modules/parasite
TARGETDIR=$DATADIR/target;TARGETS=;ACTIVE_TARGET=;TRIGGER_MODE=prop
[ ! -f "$CONF" ] || . "$CONF"
json_escape() { printf %s "$1"; }
valid_package() { return 0; }
armed_any() { return 1; }
pid_record_alive() { return 1; }
app_libdir() { return 1; }
deployed_layer() { return 1; }
pm() {
 case "$1" in
 list) [ ! -f "$BASE/packages" ] || cat "$BASE/packages";;
 path) if grep -qx "package:$2" "$BASE/packages" 2>/dev/null; then
   if [ -f "$BASE/apks" ]; then cat "$BASE/apks";else echo "package:$BASE/external/base.apk";fi
   fi;;
 esac
}
dumpsys() { echo "versionName=$(cat "$BASE/version")";echo versionCode=146; }
. "$BASE/layer.sh"
case "$1" in scan) layer_scan;; status) layer_status;; select) layer_select "$2" "$3";; prepare) layer_prepare;; esac
'''.replace('__BASE__',base)
  d.write(base+'/harness.sh',harness);d.write(base+'/version','fixture1')
  value=json.loads(run('select extended').stdout);check('isolated missing source saved but unavailable',not value['available'])
  check('isolated missing source prepare fails',run('prepare').returncode!=0)
  d.write(base+'/packages','package:org.renderdoc.renderdoccmd.fixture\n')
  value=json.loads(run('select extended').stdout);check('isolated single candidate auto selected',value['package']=='org.renderdoc.renderdoccmd.fixture' and value['available'])
  result=run('prepare');check('isolated fresh source prepared',result.returncode==0,result.stdout)
  d.write(base+'/packages','');check('removed selected package does not use stale prepared copy',run('prepare').returncode!=0)
  value=json.loads(run('select extended').stdout);check('removed package identity retained',value['package']=='org.renderdoc.renderdoccmd.fixture' and not value['available'])
  d.write(base+'/packages','package:org.renderdoc.renderdoccmd.fixture\n');d.write(base+'/version','fixture2')
  d.root('cp /data/adb/modules/parasite/tools/'+SOURCE+' '+base+'/external/lib/arm64/'+SOURCE)
  check('isolated updated source freshly copied',run('prepare').returncode==0 and d.hash(base+'/state/layers/'+bundledhash+'.so')==bundledhash)
  # Native Android zlib handles both APK forms and CRC damage independently of installed packages.
  data=(ROOT/'tools/libVkLayer_GLES_RenderDoc_patched.so').read_bytes()
  with tempfile.TemporaryDirectory() as tmp:
   for label,method in [('stored',zipfile.ZIP_STORED),('deflated',zipfile.ZIP_DEFLATED)]:
    apk=Path(tmp)/(label+'.apk')
    with zipfile.ZipFile(apk,'w',compression=method) as z:z.writestr('lib/arm64-v8a/'+SOURCE,data)
    remote=base+'/'+label+'.apk';d.adb('push',str(apk),remote)
    output=base+'/'+label+'.so';result=native('prepare',remote,output)
    check('Android zlib '+label+' exact extraction',result.returncode==0 and d.hash(output)==bundledhash,result.stdout)
    check(label+' refuses existing output',native('prepare',remote,output).returncode!=0)
   corrupt=Path(tmp)/'corrupt.apk';payload=bytearray((Path(tmp)/'stored.apk').read_bytes());payload[1000]^=1;corrupt.write_bytes(payload)
   d.adb('push',str(corrupt),base+'/corrupt.apk');check('Android native CRC damage refused',native('prepare',base+'/corrupt.apk',base+'/bad.so').returncode!=0)
  d.root('rm -f '+base+'/external/lib/arm64/'+SOURCE)
  d.write(base+'/external/base.apk','base without matching ARM64 entry')
  d.write(base+'/apks','package:'+base+'/external/base.apk\npackage:'+base+'/deflated.apk\n')
  value=json.loads(run('status').stdout)
  check('base without layer falls through to ARM64 split APK',value['available'] and value['input']==base+'/deflated.apk',value)
  check('split APK fresh preparation content hash',run('prepare').returncode==0 and d.hash(base+'/state/layers/'+bundledhash+'.so')==bundledhash)
  d.write(base+'/state/config.sh','layer_source=bundled\nlayer_package=\n')
  d.write(base+'/packages','package:org.renderdoc.renderdoccmd.fixture\npackage:org.renderdoc.renderdoccmd.other\n')
  check('multiple valid device candidates require explicit choice',run('select extended').returncode!=0)
  value=json.loads(run('select extended org.renderdoc.renderdoccmd.other').stdout)
  check('explicit device candidate choice persisted',value['package']=='org.renderdoc.renderdoccmd.other' and value['available'])
  check('failed output removed',d.root('test ! -e '+base+'/bad.so',check=False).returncode==0)
  check('installed library and bundled library untouched',d.hash(original['input'])==sourcehash and d.hash('/data/adb/modules/parasite/tools/'+SOURCE)==bundledhash)
  report['complete']=True;publish()
 finally:
  # The exact UUID directory was created by this invocation; no installed package is modified.
  d.root('rm -rf '+base,check=False)
 print('LAYER SANDBOX ACCEPTANCE PASS',flush=True)
if __name__=='__main__':main()
