"""Independent native APK/ELF checks and source switch/deployment regressions."""
import hashlib,json,os,struct,subprocess,tempfile,unittest,zipfile
from pathlib import Path
from test_layer_deployment import DeploymentTests,ROOT,SOURCE

class NativeLayerTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.temp=tempfile.TemporaryDirectory();cls.binary=Path(cls.temp.name)/'layer'
  command=['cc','-std=c99','-D_DEFAULT_SOURCE','-Wall','-Wextra','-Werror',str(ROOT/'module/src/rdoc_layer.c'),'-o',str(cls.binary)]
  ndk=Path(os.environ.get('ANDROID_NDK_R16B') or os.environ.get('HOME')+'/android-ndk-r16b')/'sysroot/usr/include'
  if ndk.is_dir():command+=['-idirafter',str(ndk),'/lib/x86_64-linux-gnu/libz.so.1']
  else:command+=['-lz']
  subprocess.run(command,check=True)
  cls.layer=(ROOT/'tools/libVkLayer_GLES_RenderDoc_patched.so').read_bytes()
 @classmethod
 def tearDownClass(cls):cls.temp.cleanup()
 def run_native(self,*args):return subprocess.run([str(self.binary),*map(str,args)],capture_output=True,text=True,timeout=10)
 def test_real_bundled_elf_sha(self):
  result=self.run_native('inspect',ROOT/'tools/libVkLayer_GLES_RenderDoc_patched.so')
  self.assertEqual(result.returncode,0,result.stderr)
  self.assertEqual(json.loads(result.stdout)['sha256'],hashlib.sha256(self.layer).hexdigest())
 def test_stored_and_deflated_exact_entry_and_output(self):
  with tempfile.TemporaryDirectory() as folder:
   root=Path(folder)
   for method in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED):
    apk=root/f'{method}.apk';out=root/f'{method}.so'
    with zipfile.ZipFile(apk,'w',compression=method) as z:
     z.writestr('../escape.so',b'not a library');z.writestr('lib/arm64-v8a/'+SOURCE,self.layer)
    result=self.run_native('prepare',apk,out)
    self.assertEqual(result.returncode,0,result.stderr);self.assertEqual(out.read_bytes(),self.layer)
    self.assertEqual(json.loads(result.stdout)['sha256'],hashlib.sha256(self.layer).hexdigest())
    self.assertNotEqual(self.run_native('prepare',apk,out).returncode,0)
   self.assertFalse((root/'escape.so').exists())
 def test_crc_corruption_duplicate_missing_and_arm32(self):
  with tempfile.TemporaryDirectory() as folder:
   root=Path(folder)
   for label,names in [('missing',['lib/armeabi-v7a/'+SOURCE]),('duplicate',['lib/arm64-v8a/'+SOURCE]*2)]:
    apk=root/(label+'.apk')
    with zipfile.ZipFile(apk,'w') as z:
     for name in names:z.writestr(name,self.layer)
    self.assertNotEqual(self.run_native('inspect',apk).returncode,0)
   apk=root/'crc.apk'
   with zipfile.ZipFile(apk,'w') as z:z.writestr('lib/arm64-v8a/'+SOURCE,self.layer)
   data=bytearray(apk.read_bytes());data[1000]^=1;apk.write_bytes(data)
   self.assertNotEqual(self.run_native('inspect',apk).returncode,0)
   arm=root/'arm.so';data=bytearray(self.layer);struct.pack_into('<H',data,18,40);arm.write_bytes(data)
   self.assertNotEqual(self.run_native('inspect',arm).returncode,0)
 def test_missing_gles_symbol_and_truncated_elf(self):
  with tempfile.TemporaryDirectory() as folder:
   path=Path(folder)/'bad.so'
   path.write_bytes(self.layer.replace(b'AndroidGLESLayer_Initialize',b'XndroidGLESLayer_Initialize'))
   self.assertNotEqual(self.run_native('inspect',path).returncode,0)
   path.write_bytes(b'\x7fELF');self.assertNotEqual(self.run_native('inspect',path).returncode,0)
 def test_full_output_device_failure(self):
  # /dev/full already exists and is never opened/truncated with O_EXCL.
  result=self.run_native('prepare',ROOT/'tools/libVkLayer_GLES_RenderDoc_patched.so','/dev/full')
  self.assertNotEqual(result.returncode,0);self.assertTrue(Path('/dev/full').exists())
 def test_partial_write_enospc_removes_output(self):
  with tempfile.TemporaryDirectory() as folder:
   root=Path(folder);fault=root/'fault.c';preload=root/'fault.so';output=root/'partial.so'
   fault.write_text('''#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <unistd.h>
ssize_t write(int fd,const void *buffer,size_t size) {
 static int partial=0;ssize_t (*real_write)(int,const void*,size_t)=dlsym(RTLD_NEXT,"write");
 if(fd>2){if(!partial){partial=1;return real_write(fd,buffer,size>16?16:size);}errno=ENOSPC;return -1;}
 return real_write(fd,buffer,size);
}
''')
   subprocess.run(['cc','-shared','-fPIC',str(fault),'-ldl','-o',str(preload)],check=True)
   source=ROOT/'tools/libVkLayer_GLES_RenderDoc_patched.so';before=source.read_bytes()
   result=subprocess.run([str(self.binary),'prepare',str(source),str(output)],env=dict(os.environ,LD_PRELOAD=str(preload)),capture_output=True,text=True,timeout=10)
   self.assertNotEqual(result.returncode,0);self.assertIn('write failed',result.stderr)
   self.assertFalse(output.exists());self.assertEqual(source.read_bytes(),before)

class SourceTests(unittest.TestCase):
 setUp=DeploymentTests.setUp
 tearDown=DeploymentTests.tearDown
 run_script=DeploymentTests.run_script
 def external_fixture(self,packages=('org.renderdoc.renderdoccmd.arm64',)):
  external=self.root/'external/lib/arm64';external.mkdir(parents=True)
  (external/SOURCE).write_bytes(b'official external fixture')
  pm=self.bin/'pm';pm.write_text('#!/bin/sh\ncase "$1" in list) printf "%s\\n" '+ ' '.join('package:'+p for p in packages)+' ;; path) case "$2" in org.renderdoc.*) echo package:'+str(self.root)+'/external/base.apk ;; *) echo package:'+str(self.root)+'/app/base.apk ;; esac ;; esac\n')
  tool=self.module/'bin/rdoc-layer';tool.write_text('''#!/bin/sh
[ "$1" != prepare ] || cp "$2" "$3"
h=$(sha256sum "$2" | awk '{print $1}')
printf '{"valid":true,"size":25,"sha256":"%s"}\\n' "$h"
''')
  dumpsys=self.bin/'dumpsys';dumpsys.write_text('#!/bin/sh\necho versionName=fixture\necho versionCode=146\n');dumpsys.chmod(0o755)
  return external/SOURCE
 def test_auto_select_external_and_refresh_each_arm(self):
  source=self.external_fixture();bundled=(self.tools/SOURCE).read_bytes()
  self.run_script('layer','select','extended');self.run_script('arm')
  self.assertEqual((self.lib/'libVkLayer_Parasite.so').read_bytes(),source.read_bytes())
  self.assertEqual((self.tools/SOURCE).read_bytes(),bundled)
  status=json.loads(self.run_script('layer','status').stdout)
  self.assertFalse(status['features']['prop_trigger']);self.assertEqual(status['deployments'][0]['source'],'extended')
  self.run_script('disarm');source.write_bytes(b'updated official fixture');self.run_script('arm')
  self.assertEqual((self.lib/'libVkLayer_Parasite.so').read_bytes(),source.read_bytes())
 def test_removed_external_package_keeps_deployed_capabilities(self):
  source=self.external_fixture();source.write_bytes((self.tools/SOURCE).read_bytes())
  self.run_script('set','trigger_mode','prop');self.run_script('layer','select','extended');self.run_script('arm')
  (self.bin/'pm').write_text('#!/bin/sh\ncase "$1" in path) case "$2" in org.renderdoc.*) exit 1 ;; *) echo package:'+str(self.root)+'/app/base.apk ;; esac ;; *) exit 1 ;; esac\n')
  layer=json.loads(self.run_script('layer','status').stdout)
  self.assertFalse(layer['available']);self.assertIn('未安装',layer['reason'])
  self.assertEqual(layer['features'],{'prop_trigger':True,'overlay_control':True,'short_hook':True})
  self.assertEqual(layer['effective_trigger_mode'],'prop');self.assertEqual(layer['deployments'][0]['source'],'extended')
  overview=json.loads(self.run_script('overview').stdout)['layer_selection']
  self.assertFalse(overview['available']);self.assertEqual(overview['features'],{'prop_trigger':True,'overlay_control':True,'short_hook':True})
  self.assertEqual(overview['effective_trigger_mode'],'prop');self.assertEqual(len(overview['deployments']),1)
 def test_selected_external_survives_switch_and_package_removal(self):
  self.external_fixture();self.run_script('layer','select','extended')
  self.run_script('layer','select','bundled')
  (self.bin/'pm').write_text('#!/bin/sh\nexit 1\n')
  value=json.loads(self.run_script('layer','select','extended').stdout)
  self.assertEqual(value['package'],'org.renderdoc.renderdoccmd.arm64')
  self.assertFalse(value['available'])
  self.assertNotEqual(self.run_script('arm',check=False).returncode,0)
 def test_external_arm_does_not_apply_saved_overlay(self):
  self.run_script('overlay','0');self.external_fixture();self.run_script('layer','select','extended')
  (self.root/'props.log').write_text('')
  self.run_script('arm')
  self.assertNotIn('debug.rdoc.overlay 0',(self.root/'props.log').read_text())
 def test_overview_reports_actual_known_external_build(self):
  source=self.external_fixture();source.write_bytes((self.tools/SOURCE).read_bytes())
  self.run_script('set','trigger_mode','prop');self.run_script('layer','select','extended');self.run_script('arm')
  value=json.loads(self.run_script('overview').stdout)['layer_selection']
  self.assertTrue(value['features']['prop_trigger']);self.assertEqual(value['effective_trigger_mode'],'prop')
  self.assertEqual(value['deployments'][0]['source'],'extended')
  self.assertEqual(value['deployments'][0]['sha256'],hashlib.sha256(source.read_bytes()).hexdigest())
 def test_multiple_candidates_require_explicit_selection(self):
  self.external_fixture(('org.renderdoc.renderdoccmd.arm64','org.renderdoc.renderdoccmd.other'))
  before=self.config.read_bytes()
  self.assertNotEqual(self.run_script('layer','select','extended',check=False).returncode,0)
  self.assertEqual(self.config.read_bytes(),before)
  self.run_script('layer','select','extended','org.renderdoc.renderdoccmd.other')
  self.assertIn('org.renderdoc.renderdoccmd.other',self.config.read_text())
 def test_preparation_failure_does_not_use_previous_staged_library(self):
  self.external_fixture();self.run_script('layer','select','extended');self.run_script('arm');self.run_script('disarm')
  (self.module/'bin/rdoc-layer').write_text('#!/bin/sh\nexit 1\n')
  self.assertNotEqual(self.run_script('arm',check=False).returncode,0)
  self.assertEqual(list(self.lib.iterdir()),[])
 def test_source_changes_during_copy_abort_deployment(self):
  source=self.external_fixture();self.run_script('layer','select','extended')
  (self.module/'bin/rdoc-layer').write_text('''#!/bin/sh
if [ "$1" = prepare ]; then cp "$2" "$3";printf replacement > "$2";else
h=$(sha256sum "$2" | awk '{print $1}');printf '{"valid":true,"size":25,"sha256":"%s"}\\n' "$h"
fi
''')
  result=self.run_script('arm',check=False)
  self.assertNotEqual(result.returncode,0);self.assertIn('来源文件变化',result.stdout)
  self.assertEqual(list(self.lib.iterdir()),[]);self.assertEqual(source.read_bytes(),b'replacement')
 def test_package_updates_during_copy_abort_deployment(self):
  self.external_fixture();version=self.root/'version';version.write_text('before')
  (self.bin/'dumpsys').write_text('#!/bin/sh\necho versionName=$(cat '+str(version)+')\necho versionCode=146\n')
  self.run_script('layer','select','extended')
  tool=self.module/'bin/rdoc-layer';tool.write_text(tool.read_text().replace('cp "$2" "$3"','{ cp "$2" "$3"; echo after > '+str(version)+'; }'))
  result=self.run_script('arm',check=False)
  self.assertNotEqual(result.returncode,0);self.assertIn('RenderDocCmd 更新',result.stdout)
  self.assertEqual(list(self.lib.iterdir()),[])
 def test_corrupt_copy_with_unchanged_source_is_rejected(self):
  source=self.external_fixture();self.run_script('layer','select','extended')
  original=source.read_bytes()
  (self.module/'bin/rdoc-layer').write_text('''#!/bin/sh
if [ "$1" = prepare ]; then printf corrupted > "$3"; else
h=$(sha256sum "$2" | awk '{print $1}')
printf '{"valid":true,"size":25,"sha256":"%s"}\\n' "$h"
fi
''')
  result=self.run_script('arm',check=False)
  self.assertNotEqual(result.returncode,0);self.assertIn('复制内容',result.stdout)
  self.assertEqual(source.read_bytes(),original);self.assertEqual(list(self.lib.iterdir()),[])
 def test_bundled_readonly_status_and_no_import_escape(self):
  before=self.config.read_bytes();status=json.loads(self.run_script('layer','status').stdout)
  self.assertTrue(status['available']);self.assertTrue(status['features']['short_hook'])
  self.assertEqual(self.config.read_bytes(),before)
  self.assertNotEqual(self.run_script('import-layer',str(self.tools/SOURCE),check=False).returncode,0)
 def test_missing_external_blocks_arm_no_fallback(self):
  (self.bin/'pm').write_text('#!/bin/sh\n[ "$1" != list ] || exit 0\nexit 1\n')
  result=self.run_script('layer','select','extended')
  self.assertFalse(json.loads(result.stdout)['available'])
  self.assertNotEqual(self.run_script('arm',check=False).returncode,0)
  self.assertEqual(list(self.lib.iterdir()),[])
  self.run_script('layer','select','bundled')
  (self.bin/'pm').write_text('#!/bin/sh\necho package:'+str(self.root)+'/app/base.apk\n')
  self.run_script('arm')
  self.assertTrue((self.lib/'libVkLayer_Parasite.so').exists())
 def test_armed_source_change_rejected_and_preferences_preserved(self):
  self.run_script('set','trigger_mode','prop');self.run_script('set','overlay','0');self.run_script('arm')
  before=self.config.read_bytes()
  self.assertNotEqual(self.run_script('layer','select','extended',check=False).returncode,0)
  self.assertEqual(self.config.read_bytes(),before)
  self.run_script('disarm');(self.bin/'pm').write_text('#!/bin/sh\n[ "$1" != list ] || exit 0\nexit 1\n')
  self.run_script('layer','select','extended')
  self.assertIn('trigger_mode=',self.config.read_text());self.assertIn('overlay=',self.config.read_text())
  self.assertNotEqual(self.run_script('trigger','1','prop',check=False).returncode,0)
  self.assertNotEqual(self.run_script('overlay','0',check=False).returncode,0)
  self.assertNotEqual(self.run_script('compat-set','com.example.game','hook_policy','legacy',check=False).returncode,0)
  self.assertEqual(json.loads(self.run_script('layer','status').stdout)['effective_trigger_mode'],'socket')
def load_tests(loader,tests,pattern):
 return unittest.TestSuite([loader.loadTestsFromTestCase(NativeLayerTests),loader.loadTestsFromTestCase(SourceTests)])
