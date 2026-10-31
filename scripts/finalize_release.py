"""Audit matched runtime bytes and original RDCs; assemble release artifacts and evidence."""
import argparse, datetime, hashlib, json, re, shutil, subprocess, zipfile
from pathlib import Path
from release_spec import ROOT, release_spec
from validate_release import Device, APP, PROPS, SETTINGS
WORK=ROOT/'local/repair-v0.7.0'
RELEASE=ROOT/'local/release-v0.7.0'
def sha(path):
 with Path(path).open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
def save(path,value): Path(path).write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n',encoding='utf8',newline='\n')
def audit():
 d=Device(); spec=release_spec(); d.run('capture','sync'); status=d.status()
 baseline=json.loads((WORK/'device-baseline.json').read_text(encoding='utf8'))
 validation=json.loads((WORK/'device-validation.json').read_text(encoding='utf8'))
 assert validation['complete'] and all(c['passed'] for c in validation['checks'])
 for name in ['app-validation.json','device-faults.json','device-agent-stop.json']:
  evidence=json.loads((WORK/name).read_text(encoding='utf8'))
  checks=evidence if isinstance(evidence,list) else evidence['checks']
  assert checks and all(c['passed'] for c in checks),name
 assert json.loads((WORK/'rollback-rehearsal.json').read_text(encoding='utf8'))['executed']
 properties=dict(re.findall(r'^\[([^]]+)\]: \[(.*)\]$',baseline['properties'],re.M))
 restored_props={key:d.root('getprop '+key).stdout.strip() for key in PROPS}
 assert all(value==properties.get(key,'') for key,value in restored_props.items()),restored_props
 restored_settings={key:d.root('settings get global '+key).stdout.strip() for key in SETTINGS}
 assert restored_settings==validation['before']['settings'],restored_settings
 assert status['api']==spec['api'] and status['module']['version']==spec['module_version']
 assert not status['armed'] and status['agent']['running']
 assert d.root('cat /data/adb/parasite/config.sh').stdout.strip()==baseline['config'].strip()
 assert all(not t['deployed'] and not t['pid'] for t in status['targets'])
 backup=Path((WORK/'backup-location.txt').read_text(encoding='utf8').strip())
 manifest=json.loads((backup/'captures/manifest.json').read_text(encoding='utf8'))
 assert manifest['complete'] and manifest['expected_count']==manifest['actual_count']==4
 hashes={}
 for entry in manifest['files']:
  assert sha(entry['backup'])==entry['sha256']==d.hash(entry['source'])
  hashes[entry['source']]=entry['sha256']
 assert {c['path'] for c in status['captures']}==set(hashes)
 apk=ROOT/'app/build/app/outputs/flutter-apk/app-release.apk'
 installed=d.adb('shell','pm','path',APP).stdout.splitlines()[0].removeprefix('package:')
 assert d.hash(installed)==sha(apk)
 files={}
 with zipfile.ZipFile(ROOT/'local'/spec['module_zip']) as z:
  assert not any('.til' in n or n.startswith('src/') for n in z.namelist())
  for n in z.namelist():
   if n.endswith('/'): continue
   h=hashlib.sha256(z.read(n)).hexdigest()
   actual=d.hash('/data/adb/modules/parasite/'+n)
   if n!='module.prop': assert actual==h,n
   else:
    expected_prop=dict(line.split('=',1) for line in z.read(n).decode().splitlines() if '=' in line)
    runtime_prop=dict(line.split('=',1) for line in d.root('cat /data/adb/modules/parasite/module.prop').stdout.splitlines() if '=' in line)
    assert all(runtime_prop.get(k)==v for k,v in expected_prop.items() if k!='description'),runtime_prop
   files[n]={'sha256':h,'runtime_sha256':actual}
 services=d.adb('shell','dumpsys','activity','services',APP).stdout
 assert '(nothing)' in services,services
 agents=[l for l in d.root('ps -A -o PID,ARGS').stdout.splitlines() if l.strip().endswith('sh /data/adb/modules/parasite/bin/rdoc-agent.sh')]
 assert len(agents)==1,agents
 permissions=json.loads((WORK/'ui-permissions-before.json').read_text(encoding='utf8'))
 appop=d.adb('shell','cmd','appops','get',APP,'SYSTEM_ALERT_WINDOW').stdout
 assert re.search(r'SYSTEM_ALERT_WINDOW: (\w+)',appop).group(1)==re.search(r'SYSTEM_ALERT_WINDOW: (\w+)',permissions['overlay_op']).group(1)
 package_info=d.adb('shell','dumpsys','package',APP).stdout
 assert 'android.permission.POST_NOTIFICATIONS: granted='+permissions['notification'].split(',')[0] in package_info
 result={'audited_at':datetime.datetime.now().astimezone().isoformat(),'expected':spec,'device':'HA29QMVJ','android':15,'api_level':35,'complete':True,'original_rdc_hashes':hashes,'original_count':4,'config_restored':True,'properties':restored_props,'settings':restored_settings,'armed':False,'agent_processes':agents,'app_services':services,'installed_apk_sha256':sha(apk),'module_files':files,'backup':str(backup)}
 save(WORK/'final-audit.json',result);save(WORK/'final-status.json',status)
 return result

def package(result):
 spec=release_spec(); RELEASE.mkdir(exist_ok=True,parents=True)
 artifacts={spec['module_zip']:ROOT/'local'/spec['module_zip'],'parasite.apk':ROOT/'app/build/app/outputs/flutter-apk/app-release.apk','rdoc-capture':ROOT/'module/bin/rdoc-capture','rdoc-trigger':ROOT/'module/bin/rdoc-trigger','VALIDATION_0.7.0.md':ROOT/'docs/reports/VALIDATION_0.7.0.md','API_4.md':ROOT/'docs/reference/API_4.md'}
 for n,p in artifacts.items():shutil.copy2(p,RELEASE/n)
 evidence=RELEASE/'evidence';evidence.mkdir(exist_ok=True)
 evidence_names={'apk-build.txt','apk-signature.txt','original-signature.txt','rollback-signature.txt','deployment.json','device-agent-stop.json','device-faults.json','device-faults.log','device-validation.json','device-validation.log','app-validation.json','app-validation.log','flutter-analyze.log','flutter-tests.log','python-tests.log','webui-tests.log','package-build.log','rollback-rehearsal.json','rollback-manifest.json','rollback-last.json','upgrade-task-state.json','ui-permissions-before.json','downloads-before.json','overlay.log','overlay.png','overlay-game.png','share.png','final-audit.json','final-status.json','rollback-check.log','native-elf.txt'}
 for name in evidence_names:
  p=WORK/name
  if p.is_file():shutil.copy2(p,evidence/p.name)
 rollback=RELEASE/'rollback';rollback.mkdir(exist_ok=True)
 shutil.copy2(WORK/'rollback-source/app/build/app/outputs/flutter-apk/app-release.apk',rollback/'baseline-code3.apk')
 shutil.copy2(WORK/'device-baseline.json',rollback/'device-baseline.json')
 # Recovery inputs stay local; archive contains private App data, so is not duplicated.
 for n in ['rollback_release.py','validate_release.py','release_spec.py']:shutil.copy2(ROOT/'scripts'/n,rollback/n)
 source=(rollback/'rollback_release.py').read_text(encoding='utf8').replace("WORK=ROOT/'local/repair-v0.7.0'","WORK=Path(__file__).resolve().parent").replace("APK=WORK/'rollback-source/app/build/app/outputs/flutter-apk/app-release.apk'","APK=WORK/'baseline-code3.apk'")
 (rollback/'rollback_release.py').write_text(source,encoding='utf8',newline='\n')
 shutil.copy2(WORK/'backup-location.txt',rollback/'backup-location.txt')
 shutil.copy2(WORK/'rollback-manifest.json',rollback/'rollback-manifest.json')
 build={**spec,'device':'HA29QMVJ','android_api':35,'source_baseline':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),'source_dirty':True,'capture_layer_unchanged':True,'signing_certificate_sha256':'4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc','toolchain':'NDK r16b / arm64-v8a / API 23 / libc++_static','min_sdk':26,'capture_protocol':9,'audit':result['audited_at'],'backup':result['backup'],'rollback_version_code':3}
 save(RELEASE/'BUILD_INFO.json',build)
 (RELEASE/'README.md').write_text('''# Parasite v0.7.0 / API 4 / App 0.3.0+3

已在 HA29QMVJ / Android 15 部署并验收，原有 4 个 RDC 数量及 SHA-256 保持一致。
模块 ZIP 和 App 需配套更新。APK 保留原签名、包名和数据。完整协议见 API_4.md，逐项结果及覆盖限制见 VALIDATION_0.7.0.md。

安装 App：`adb -s HA29QMVJ install -r parasite.apk`。模块使用 KernelSU 管理器安装 ZIP。

回滚检查：`python rollback/rollback_release.py --check`；应用回滚：`python rollback/rollback_release.py --apply`。
回滚 APK 仍为 versionCode 3，避免 release 降级安装。回滚依赖 BUILD_INFO.json 指向的完整备份和设备临时目录中的基线 archive。该 archive 与 App 私有数据不重复放入发布目录；不含签名私钥。

SHA256SUMS 覆盖产物、回滚包和证据。API 26–28 保存器路径通过 JVM 异常/生命周期模拟；未在 API 26–28 真机验证。
''',encoding='utf8',newline='\n')
 sums=''.join(f'{sha(p)}  {p.relative_to(RELEASE).as_posix()}\n' for p in sorted(RELEASE.rglob('*')) if p.is_file() and p.name!='SHA256SUMS')
 (RELEASE/'SHA256SUMS').write_text(sums,encoding='utf8',newline='\n')
 print('RELEASE PASS: '+str(RELEASE))
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--audit-only',action='store_true');a=p.parse_args()
 result=audit()
 if not a.audit_only: package(result)