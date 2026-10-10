"""Restore test configuration, verify matched device bytes and assemble the realtime release."""
import argparse,datetime,hashlib,json,re,shlex,shutil,subprocess,zipfile
from pathlib import Path
from validate_release import Device,ROOT,APP,PRIVATE,COLLECT,restore,PROPS,SETTINGS
from release_spec import release_spec
WORK=ROOT/'local/realtime-v0.10.0';RELEASE=ROOT/'local/release-v0.10.0';FIXTURE='com.rdcparasite.fixture.multiwindow'
def read(name):return json.loads((WORK/name).read_text(encoding='utf8'))
def sha(path):
    with Path(path).open('rb') as file:return hashlib.file_digest(file,'sha256').hexdigest()
def save(name,value):(WORK/name).write_text(json.dumps(value,ensure_ascii=False,indent=2),encoding='utf8')

def prune_test_index(d,identities):
    """Only remove orphaned records belonging to the explicitly recorded test IDs."""
    identities=sorted(set(identities))
    assert all(re.fullmatch('[a-f0-9]{32}',i) for i in identities)
    assert not set(identities).intersection(read('baseline.json')['capture_hashes'])
    script=f'''test_index={shlex.quote(COLLECT+'/.parasite-index')}
test_ids=' {' '.join(identities)} '
test_removed=0
for test_id in {' '.join(identities)}; do
  test_meta="$test_index/$test_id.meta"
  if [ -f "$test_meta" ]; then
    IFS= read -r test_pkg < "$test_meta"
    case "$test_pkg" in {FIXTURE}|com.studiobside.starMain) ;; *) exit 1 ;; esac
    test_path=$(sed -n '4p' "$test_meta" | base64 -d)
    test_target=$(sed -n '7p' "$test_meta" | base64 -d)
    [ ! -e "$test_path" ] && [ ! -L "$test_path" ] && [ ! -e "$test_target" ] || exit 1
    rm -f "$test_meta" || exit 1
    test_removed=$((test_removed+1))
  fi
  rm -f "/data/adb/parasite/capture-locks/$test_id.lock" {shlex.quote(PRIVATE+'/thumbs/')}"$test_id.jpg" || exit 1
done
for test_lookup in "$test_index"/lookup-*; do
  [ -f "$test_lookup" ] || continue
  test_ref=; IFS= read -r test_ref < "$test_lookup" || :
  case "$test_ids" in *" $test_ref "*) [ -z "$test_ref" ] || rm -f "$test_lookup" ;; esac
done
printf '%s\\n' "$test_removed"
'''
    return int(d.root(script).stdout.strip())

def cleanup():
    d=Device();baseline=read('baseline.json');live=json.loads(d.run('target','status').stdout)
    assert not live.get('capturing')
    d.adb('shell','am','force-stop',APP)
    if live.get('state')=='connected':d.run('target','release',live['session'])
    d.run('agent','stop')
    d.run('disarm') # All six test deployments, before restoring the five original targets.
    print('Stopped test clients; inventorying test-owned artifacts',flush=True)
    d.run('capture','sync',timeout=660)
    caps=json.loads(d.run('capture','list',timeout=660).stdout);owned={c['capture_id'] for c in caps if c['package']==FIXTURE}
    assert not owned.intersection(read('baseline.json')['capture_hashes'])
    jobs=d.root('for f in /data/adb/parasite/export-jobs/*/capture_id; do [ -f "$f" ] && printf "%s " "$f" && cat "$f"; done',check=False).stdout.splitlines()
    removed_jobs=[]
    for entry in jobs:
        path,identity=entry.split()
        if identity not in owned and path.split('/')[-2]!=read('timing.json').get('export_job_id'):continue
        job=path.split('/')[-2];assert re.fullmatch('[a-f0-9-]+',job)
        state=json.loads(d.run('capture','export-status',job).stdout);assert state['state'] in ('done','error','cancelled')
        directory='/data/adb/parasite/export-jobs/'+job
        d.root('rm -rf '+shlex.quote(directory));removed_jobs.append(job)
    deleted=json.loads(d.run('capture','delete-all',FIXTURE,timeout=660).stdout);assert not deleted['failed']
    assert set(deleted['deleted'])==owned
    print('Removed fixture artifacts: '+str(len(owned)),flush=True)
    real_test_ids=[]
    for row in read('vulkan.json')['captures']+read('vulkan-steady.json')['captures']:
        identity=row['artifact']['capture_id'];assert identity not in baseline['capture_hashes']
        result=d.run('capture','delete',identity)
        assert result.returncode==0
        real_test_ids.append(identity)
    removed_index=prune_test_index(d,list(owned)+real_test_ids)
    d.root('rm -rf '+shlex.quote(PRIVATE+'/realtime-acceptance'))
    if d.root('pm path '+FIXTURE,check=False).stdout.strip():d.adb('uninstall',FIXTURE)
    restore(d,baseline)
    print('Original config/properties/settings restored',flush=True)
    d.run('capture','sync');status=d.status();d.write('/data/adb/parasite/status-cache.json',json.dumps(status,ensure_ascii=False))
    d.adb('shell','am','start','-n',APP+'/.MainActivity')
    save('cleanup.json',{'complete':True,'fixture_capture_ids':sorted(owned),'real_test_capture_ids':real_test_ids,'removed_test_index_records':removed_index,'removed_export_jobs':removed_jobs,'config_restored':d.root('cat /data/adb/parasite/config.sh').stdout==baseline['config']})
    print('TEST FIXTURE CLEANUP AND ORIGINAL CONFIG RESTORE PASS',flush=True)

def audit():
    d=Device();baseline=read('baseline.json');spec=release_spec();status=d.status()
    assert d.root('cat /data/adb/parasite/config.sh').stdout==baseline['config']
    assert not status['armed'] and status['agent']['running'] and status['api']==4 and status['capabilities']['realtime_control']
    props={key:d.root('getprop '+key).stdout.strip() for key in PROPS}
    settings={key:d.root('settings get global '+key).stdout.strip() for key in SETTINGS}
    assert props==baseline['props'] and settings==baseline['settings']
    assert not d.root('pm path '+FIXTURE,check=False).stdout.strip()
    assert all(not target['deployed'] for target in status['targets'])
    captures={c['capture_id']:c for c in status['captures']};preserved={}
    for identity,digest in baseline['capture_hashes'].items():
        assert identity in captures and d.hash(captures[identity]['path'])==digest,identity
        preserved[identity]=digest
    print('Original capture IDs and SHA-256 preserved: '+str(len(preserved)),flush=True)
    assert not any(c['package']==FIXTURE for c in captures.values())
    for row in read('vulkan.json')['captures']+read('vulkan-steady.json')['captures']:
        identity=row['artifact']['capture_id'];assert identity not in captures and identity in read('cleanup.json')['real_test_capture_ids']
    assert len(captures)==len(preserved)
    assert status['layer']['sha256']==baseline['status']['layer']['sha256']
    apk=ROOT/'app/build/app/outputs/flutter-apk/app-release.apk'
    installed=d.adb('shell','pm','path',APP).stdout.splitlines()[0].removeprefix('package:')
    assert d.hash(installed)==sha(apk)
    module={}
    with zipfile.ZipFile(ROOT/'local'/spec['module_zip']) as archive:
        for name in archive.namelist():
            if name.endswith('/'):continue
            expected=hashlib.sha256(archive.read(name)).hexdigest();actual=d.hash('/data/adb/modules/parasite/'+name)
            if name!='module.prop':assert actual==expected,name
            else:
                intended=dict(line.split('=',1) for line in archive.read(name).decode().splitlines() if '=' in line)
                runtime=dict(line.split('=',1) for line in d.root('cat /data/adb/modules/parasite/module.prop').stdout.splitlines() if '=' in line)
                assert all(runtime.get(key)==value for key,value in intended.items() if key!='description')
            module[name]={'packaged_sha256':expected,'installed_sha256':actual}
    processes=d.root('ps -A -o PID,ARGS').stdout.splitlines()
    agents=[line for line in processes if line.strip().endswith('sh /data/adb/modules/parasite/bin/rdoc-agent.sh')]
    loggers=[line for line in processes if line.strip().endswith('rdoc-log-worker.sh /data/adb/modules/parasite /data/adb/parasite')]
    assert len(agents)==len(loggers)==1,(agents,loggers)
    logs=d.root('ls -l /data/adb/parasite/logs').stdout
    assert all(kind+'-2026-10-10.log' in logs for kind in ('agent','control','collect','runtime'))
    assert not subprocess.check_output(['git','-C',str(ROOT.parent/'renderdic'),'status','--porcelain'],text=True).strip()
    result={'complete':True,'date':datetime.datetime.now().astimezone().isoformat(),'device':'HA29QMVJ','original_count':len(preserved),'final_count':len(captures),'original_ids_and_sha256':preserved,'installed_apk_sha256':sha(apk),'module_files':module,'capture_so_sha256':status['layer']['sha256'],'capture_so_source_unchanged':True,'properties':props,'settings':settings,'config_restored':True,'agents':agents,'log_workers':loggers,'logs':logs}
    save('final-audit.json',result);save('final-status.json',status);print('FINAL DEVICE/BYTES/ORIGINAL 20 RDC AUDIT PASS',flush=True)
    return result

def rollback_package():
    RELEASE.mkdir(parents=True,exist_ok=True);bundle=RELEASE/'rollback.zip'
    explanation='''Parasite v0.9.0 / 原 App 0.5.0 回滚包。
运行 python rollback_realtime.py 检查；连接 HA29QMVJ 后运行 python rollback_realtime.py --apply 恢复。
保留当前 APK/模块/配置的恢复快照，原有公开 RDC 和新版本按天日志保留。
优先安装原版 APK。Android 拒绝降级时，改用 rollback-compatible.apk（原 APK 代码和资源逐项 SHA-256 不变，仅 versionCode 提升到 6 后用原密钥重签）。不卸载生产 App，也不清除其数据。
rollback-module-data.tar 是更新前完整模块和模块数据目录。baseline.json 保存原配置和 20 个原 RDC 的 ID/校验和。
签名私钥不包含在包内。原 APK 已实机回滚后重新升级；兼容 APK 仅完成静态校验，完整模块恢复未在本轮执行。
'''
    with zipfile.ZipFile(bundle,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as archive:
        for name in ('rollback.apk','rollback-compatible.apk','rollback-module-data.tar','baseline.json','rollback-manifest.json','rollback-apk-audit.json'):archive.write(WORK/name,name)
        for name in ('rollback_realtime.py','validate_release.py','release_spec.py'):archive.write(ROOT/'scripts'/name,name)
        archive.writestr('README.txt',explanation)
    print('ROLLBACK PACKAGE '+str(bundle),flush=True)

def report(result):
    timing=read('timing.json');idle=read('idle.json');vulkan=read('vulkan.json');steady=read('vulkan-steady.json');interaction=read('interaction.json')
    assert all(value['complete'] for value in (timing,idle,vulkan,steady,interaction,read('busy-final.json'),read('folder-final.json'),read('sync-ui.json'),read('cleanup.json')))
    assert all(c['passed'] for c in idle['checks']+interaction['checks'])
    rows='\n'.join(f"| {stage} {r['index']} | {r['click_to_send_ms']:.2f} | {r['send_to_so_start_ms']:.2f} | {r['so_start_to_end_frame_ms']:.2f} | {r['so_reported_capture_seconds']:.3f} | {r['complete_to_ready_ms']:.2f} |" for stage,data in [('加载阶段',vulkan),('稳定标题画面',steady)] for r in data['captures'])
    text=f'''# Parasite v0.10.0 / App 0.6.0+6 验证报告

在 HA29QMVJ（Lenovo Y700 / Android 15）部署同签名测试版本。API 4、RenderDoc 协议 9、捕获 SO 保持不变。测试结束恢复原配置、系统捕获属性和设置，保持未武装、代理运行；原有 {result['original_count']} 个 RDC 的 ID 与 SHA-256 全部一致。6 个真实 Vulkan 测试捕获完成校验后与夹具产物一并清理，保留截图、请求回执及文件校验和。最终 APK 和模块文件与设备实际安装字节逐项匹配。

## 时序与状态

独立实时 broker / 连接 worker 同时处理请求和 socket。捕获完成并检查文件尺寸后先发布非忙碌快照，再返回结果；移动、索引、缩略图、诊断和导出走后台。UUID 去重、截止时间、实例/version 防止重复或迟到请求；未知捕获按原 ID 查询。只读失败保留有效缓存，不设全局操作锁。

30 次连续双窗口子进程夹具捕获均成功，期间并行扫描、诊断、缩略图与导出；App/悬浮窗使用共享增量日志源。

| 指标 | 实测 P95 | 目标 | 结果 |
|---|---:|---:|---|
| 物理点击到命令发送 | {timing['click_to_send_p95_ms']:.2f} ms | ≤100 ms | 通过 |
| 完成通知及文件校验到按钮恢复 | {timing['complete_to_ready_p95_ms']:.2f} ms | ≤200 ms | 通过 |

真实 Vulkan 游戏 `com.studiobside.starMain` 共 6 次捕获：首次启动加载阶段 3 次，稳定标题画面额外 3 次。按 UI 单调时钟、控制器回执的 elapsed/unix 时间和 SO logcat 的微秒时间关联：

| 次数 | 点击→发送 ms | 发送→SO启动 ms | SO启动→帧结束 ms | SO报告捕获秒数 | 完成→按钮恢复 ms |
|---|---:|---:|---:|---:|---:|
{rows}

SO 启动→帧结束包含 GPU 准备与一帧工作，可作为准备时间上界；release SO 没有 Attempting capture 调试标记，未能精确分离纯准备时间。SO 报告秒数是其现有捕获计时器数据，不属于 Parasite 提交延迟。捕获文件通过原生文件尺寸校验、产物索引登记和 SHA-256 校验。

加载阶段第一次命令在 2.82 ms 内发送，但 SO 到 7.26 秒后才进入 StartFrameCapture；该异常仍存在并保留原始记录。按本地 SO 源码，TriggerCapture 先设置待捕获帧数，Vulkan 在后续 Present 检查并进入 StartFrameCapture；结合当时启动画面，延迟来自目标/SO 执行阶段，加载中缺少及时 Present 是合理推测，当前日志不足以确定具体阻塞位置。稳定标题画面的 3 次发送→SO启动为 6.21、29.63、8.56 ms。保留 SO 和协议 9 的本轮边界下，无法保证目标停止 Present 或正在长时间加载时立刻开始实际帧捕获。

## 闲置、并发与交互

真实等待 1、5、15 分钟，连接和原会话保持。锁屏 60 秒恢复、夹具 cgroup 冻结/解冻、broker 被杀且并发诊断、连接 worker 退出均记录恢复耗时，详见 evidence/idle.json；可恢复目标均在 5 秒内恢复。首次 15 分钟测试发现后台子进程被 Android 冻结，重复连接填满 socket 队列。修复后状态报告冻结原因并暂停重连，目标恢复运行后清零退避。保留首次失败证据 idle-before-freezer-fix.json。闲置回归完成后修复了日志进度隔离、实时 token 初始化、同步结果持久化和触摸取消收起计时器；闲置恢复核心实现未再改变，实时控制实现另外完成 30+6 次捕获和交互验收。之后最终 APK 仅补充 Flutter 产物同步提示，实时控制 Kotlin/原生实现不变；最终 APK 单独完成同步界面和安装字节验收。

全部 10 个按钮及两个进程项按下后背景变化，触摸移出取消后恢复且未提交操作。捕获中选择进程显示“正在截帧，完成后请重新选择”，重复截帧有明确拒绝，保持当前 PID/会话。进程切换、重复刷新和收起保持连接通过。主动断开/隐藏禁止自动接管，协议占用及过期/重复请求由自动化回归覆盖。

App 的“打开所在文件夹”实机进入系统 DocumentsUI FilesActivity，定位 RenderDoc 目录，没有“使用此文件夹”。目录入口使用 ACTION_VIEW，不再使用 ACTION_OPEN_DOCUMENT_TREE；失败保留复制路径入口。按类型及当地日期落盘，跨午夜/同日重启/旧日志原样归档经可注入时钟回归，没有修改设备系统时间；历史不清理。

目录 VIEW 路由与 [AOSP DocumentsUI Manifest](https://android.googlesource.com/platform/packages/apps/DocumentsUI/+/refs/heads/android16-s1-release/AndroidManifest.xml)声明一致；实机 Activity 和屏幕验证见 evidence/folder-final.json 与 folder-final.png。

## 自动化、构建与回滚

Linux 回归结果为 Ran 140 / OK（3 个 JVM 测试类在 Linux 跳过，Windows 单独验证共 17 项）。其中实时客户端 5 项通过，覆盖只读进度隔离、只读超时不查询、提交/受理/发送、未知捕获查询而不重发，以及实时请求后慢请求复用 token 和实时服务未就绪时明确拒绝。Flutter 全套测试 89 项通过，最终 analyze 无问题；原生控制器以 -Wall -Wextra -Werror 编译，APK release 构建成功。原回滚 APK 已实机安装成功后重新升级，没有卸载或清除数据，见 evidence/rollback-install.json。兼容 APK 仅完成签名和原代码/资源逐项校验，未单独实机安装。完整模块/配置回滚包通过校验，未执行完整模块回滚演练。

首组 Vulkan 测试的后台同步遇到大批夹具索引时超过脚本 180 秒等待预算，捕获本身全部完成且按钮正常恢复。之后按同一任务 ID 取得 done 结果并继续文件校验，没有重发截帧；后续脚本使用 660 秒后台等待预算及完成后读取缓存索引。完整同步在压力下仍耗时数分钟，其 queued/running/done 和进度可查询，这部分没有按实时截帧指标验收。

产物页显示排队、正在后台同步及已处理数量、完成或失败原因。最终 APK 实机下拉刷新观察到运行状态和完成提示，整个过程保留原有 20 项列表且产物操作入口可点击，见 evidence/sync-ui.json、sync-progress.png 和 sync-complete.png。该观察不占用全局操作锁，重复刷新合并到同一后台任务。

Flutter 3.47.7 / Dart 3.13.5 下载至 `C:\\Users\\Admin\\Desktop\\Projects\\parasite\\local\\toolchain\\flutter`，bin 已加入用户 PATH，重开终端生效；系统 PATH 未改。复用 Android Studio JBR 和 Android SDK，补充 android-36 / build-tools 36.0.0。控制器使用现有 NDK 30.0.16248370 / arm64 / API 26；旧 NDK 23 静态产物在该设备触发 TLS 对齐错误，所以改用 NDK 30。WSL 补充 build-essential、clang-format、zlib1g-dev 用于 Linux 测试。

回滚兼容 APK 按 [AOSP Android 二进制资源结构](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/main/libs/androidfw/include/androidfw/ResourceTypes.h)定位 versionCode 的 typed value，仅修改该值并用原签名重签；所有原 APK 代码、资源和 SO 解包内容校验一致。原 APK 完整备份仍保留。

未验证项：纯 SO 准备时间的精确边界；完整模块回滚演练；Android 26–28 的真机浏览器界面。本轮没有修改捕获 SO 来添加计时标记，也没有执行新 Git 提交。已提供 APK、模块 ZIP、回滚 ZIP、校验和及实机截图/逐次时间原始记录。
'''
    (ROOT/'docs/VALIDATION_0.10.0.md').write_text(text,encoding='utf8',newline='\n')
    return text

def package(result):
    RELEASE.mkdir(parents=True,exist_ok=True);report(result)
    for source in (ROOT/'app/build/app/outputs/flutter-apk/app-release.apk',ROOT/'local'/release_spec()['module_zip'],ROOT/'docs/VALIDATION_0.10.0.md',ROOT/'docs/REALTIME_CONTROL.md'):
        shutil.copy2(source,RELEASE/('parasite.apk' if source.suffix=='.apk' else source.name))
    evidence=RELEASE/'evidence';evidence.mkdir(exist_ok=True)
    names=['timing.json','timing-logcat.txt','interaction.json','busy-final.json','idle.json','idle-before-freezer-fix.json','idle-disconnect-reasons.txt','vulkan.json','vulkan-logcat.txt','vulkan-final-tests.txt','vulkan-artifact-resume.txt','vulkan-steady.json','vulkan-steady-logcat.txt','folder-final.json','rollback-apk-audit.json','rollback-install.json','rollback-package-check.txt','cleanup.json','final-audit.json','final-status.json','python-final-tests.txt','agent-client-final-tests.txt','android-lifecycle-final-tests.txt','realtime-client-tests.txt','flutter-final-tests.txt','flutter-final-analyze.txt','module-build.txt']
    names+=['after-30-captures.png','busy-final.png','row-final-0-down.png','row-final-1-down.png','idle-restored.png','folder-final.png','vulkan-capture-1.png','vulkan-capture-2.png','vulkan-capture-3.png']
    names+=['vulkan-stable-before.png','vulkan-steady-capture-1.png','vulkan-steady-capture-2.png','vulkan-steady-capture-3.png']
    names+=['sync-ui.json','sync-progress.png','sync-complete.png','sync-ui-tests.txt']
    names+=['final-restored.png','index-cleanup.txt']
    names+=[p.name for pattern in ('press-*-down.png','press-*-cancel.png','row-final-*-idle.png','row-final-*-cancel.png') for p in WORK.glob(pattern)]
    for name in names:
        source=WORK/name
        if source.exists():shutil.copy2(source,evidence/name)
    rollback_package()
    metadata={'release':release_spec(),'audit':result['date'],'signing_certificate_sha256':'4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc','capture_so_unchanged':True,'source_dirty':True,'flutter':'3.47.7','dart':'3.13.5','flutter_path':str(ROOT/'local/toolchain/flutter'),'user_path_added':True,'native_ndk':'30.0.16248370','capture_protocol':9}
    (RELEASE/'BUILD_INFO.json').write_text(json.dumps(metadata,indent=2),encoding='utf8')
    (RELEASE/'README.txt').write_text('App 和模块需配套升级。APK 同原签名，adb install -r parasite.apk；模块 ZIP 通过 KernelSU 管理器安装。实机现已安装测试版本。回滚：解压 rollback.zip，先运行 python rollback_realtime.py 检查，明确恢复时添加 --apply。完整结果、限制、环境路径见 VALIDATION_0.10.0.md。',encoding='utf8')
    (RELEASE/'SHA256SUMS').write_text(''.join(sha(path)+'  '+path.relative_to(RELEASE).as_posix()+'\n' for path in sorted(RELEASE.rglob('*')) if path.is_file() and path.name!='SHA256SUMS'),encoding='utf8')
    print('RELEASE PACKAGE PASS '+str(RELEASE),flush=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--cleanup',action='store_true');parser.add_argument('--rollback-only',action='store_true');args=parser.parse_args()
    if args.rollback_only:rollback_package()
    else:
        if args.cleanup:cleanup()
        package(audit())
