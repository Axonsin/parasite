"""Audit the tested device, then assemble the v0.5.0 release and evidence manifest.

Run from the repository root after all acceptance checks and state restoration.
No RDC is deleted by this script. A missing or inconsistent check stops packaging.
"""
import argparse
import datetime
import hashlib
import json
import shlex
import shutil
import subprocess
import zipfile
from pathlib import Path

from validate_export_recovery import ADB, FILES, SH, adb, root

REPO = Path(__file__).resolve().parents[1]
BACKUP = Path(r'E:\Download\RDCParasite\20260930-implementation')
LOCAL = REPO / 'local'
RELEASE = LOCAL / 'release-parasite'
GAME = 'com.hottagames.yh.laohu'
MODULE = '/data/adb/modules/parasite'


def sha256(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def save_json(path, value):
    Path(path).write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf8', newline='\n')


def audit():
    status = json.loads(root(SH + ' status'))
    assert status['api'] == 3 and status['module']['version'] == 'v0.5.0'
    assert not status['armed'] and status['agent']['running']
    assert status['config']['active_target'] == GAME
    assert all(not target['deployed'] and not target['pid'] for target in status['targets'])
    assert not root('pidof com.rdcparasite.console || true')
    services = adb('shell', 'dumpsys', 'activity', 'services', 'com.rdcparasite.console')
    assert '(nothing)' in services, services
    config = root('cat /data/adb/parasite/config.sh')
    expected = (BACKUP / 'baseline-config.sh').read_text(encoding='utf8').strip()
    assert config == expected and '\r' not in config
    assert 'active_target=' not in config
    props = status['props']
    assert props['enable_gpu_debug_layers'] == '0' and props['force_debuggable'] == '0'
    assert props['rdoc_capturenow'] == '' and props['rdoc_overlay'] == ''
    permission = adb('shell', 'dumpsys', 'package', 'com.rdcparasite.console')
    notification_permission = next(line.strip() for line in permission.splitlines()
                                   if 'android.permission.POST_NOTIFICATIONS: granted=' in line)
    assert 'granted=false' in notification_permission
    assert 'USER_SET' not in notification_permission and 'USER_FIXED' not in notification_permission
    overlay_permission = adb('shell', 'cmd', 'appops', 'get', 'com.rdcparasite.console', 'SYSTEM_ALERT_WINDOW')
    assert 'default' in overlay_permission
    assert not root('find ' + FILES + ' -maxdepth 1 -type f -name ' + shlex.quote('*.part'))
    assert not root('find /data/local/tmp -maxdepth 1 -name ' + shlex.quote('parasite-keys-*'))
    processes = root('ps -A -o PID,ARGS').splitlines()
    agents = [line.strip() for line in processes if line.strip().endswith('sh ' + MODULE + '/bin/rdoc-agent.sh')]
    assert len(agents) == 1, agents
    assert not any('getevent -ql' in line or 'rdoc-files.sh --worker' in line for line in processes)
    job_lines = root(r'find /data/adb/parasite/export-jobs -name state.json -exec cat {} \;')
    root_jobs = [json.loads(line) for line in job_lines.splitlines() if line]
    assert all(job['state'] != 'copying' for job in root_jobs)
    app_lines = root('for file in ' + FILES + r'/*.json; do cat "$file"; printf "\n"; done')
    app_jobs = [json.loads(line) for line in app_lines.splitlines() if line]
    assert all(job['state'] in ('done', 'error', 'cancelled') for job in app_jobs)
    assert sum(job['state'] == 'done' for job in app_jobs) >= 6

    manifest = json.loads((BACKUP / 'manifest.json').read_text(encoding='utf8'))
    assert len(manifest['files']) == 24
    entries = {entry['source']: entry for entry in manifest['files']}
    for entry in entries.values():
        assert entry['verified'] and entry['sha256'] == entry['device_sha256']
        assert Path(entry['backup']).stat().st_size == entry['size']
    assert len(status['captures']) == 22
    for capture in status['captures']:
        entry = entries[capture['path']]
        assert capture['package'] == GAME
        assert (capture['size'], capture['mtime']) == (entry['size'], entry['mtime'])
    fixtures = [entry for entry in entries.values() if entry['package'] == 'com.rdcparasite.console']
    assert len(fixtures) == 2
    for entry in fixtures:
        assert root('[ ! -f ' + shlex.quote(entry['source']) + ' ] && echo absent') == 'absent'

    # Preserve stdout, stderr AND return code for the ENOSPC injection.
    capture = next(c for c in status['captures'] if c['name'].endswith('12.27_frame1752.rdc'))
    source = shlex.quote(capture['path'])
    before = root('sha256sum ' + source).split()[0]
    command = f'LD_LIBRARY_PATH={MODULE}/tools {MODULE}/bin/rdoc-capture copy {source} /dev/full /data/local/tmp/parasite-enospc-progress.json /data/local/tmp/parasite-enospc-cancel'
    injection = subprocess.run(ADB + ['shell', 'su -c ' + shlex.quote(command)], capture_output=True, text=True, encoding='utf8')
    assert injection.returncode != 0 and 'No space left on device' in injection.stderr, injection
    after = root('sha256sum ' + source).split()[0]
    assert before == after == entries[capture['path']]['sha256']
    (LOCAL / 'enospc.log').write_text(f'exit={injection.returncode}\n{injection.stdout}{injection.stderr}source_sha256_before={before}\nsource_sha256_after={after}\n', encoding='utf8', newline='\n')
    root('rm -f /data/local/tmp/parasite-enospc-progress.json')

    # Re-read the persisted task with UTF-8, correcting only the earlier host decoding.
    retry_path = LOCAL / 'export-retry.json'
    retry = json.loads(retry_path.read_text(encoding='utf8'))
    retry['failed'] = next(job for job in app_jobs if job['id'] == retry['failed']['id'])
    save_json(retry_path, retry)

    apk = REPO / 'app/build/app/outputs/flutter-apk/app-release.apk'
    apk_hash = sha256(apk)
    installed_apk = adb('shell', 'pm', 'path', 'com.rdcparasite.console').splitlines()[0].removeprefix('package:')
    assert root('sha256sum ' + shlex.quote(installed_apk)).split()[0] == apk_hash
    assert 'versionName=0.2.0' in permission and 'versionCode=2 ' in permission
    zipped = LOCAL / 'parasite_v0.5.0.zip'
    module_files = {}
    with zipfile.ZipFile(zipped) as bundle:
        for name in bundle.namelist():
            if name.endswith('/'):
                continue
            digest = hashlib.sha256(bundle.read(name)).hexdigest()
            source_path = REPO / 'module' / name
            if name == 'tools/libVkLayer_GLES_RenderDoc.so':
                source_path = REPO / 'tools/libVkLayer_GLES_RenderDoc_patched.so'
            assert sha256(source_path) == digest, name
            # KernelSU consumes the installation customization script; it is not runtime code.
            device_hash = None if name == 'customize.sh' else root('sha256sum ' + shlex.quote(MODULE + '/' + name)).split()[0]
            # customize.sh may update the installed description, but API/version were checked above.
            if name not in ('module.prop', 'customize.sh'):
                assert device_hash == digest, name
            module_files[name] = {'sha256': digest, 'device_sha256': device_hash}
    assert module_files['tools/libVkLayer_GLES_RenderDoc.so']['sha256'] == status['layer']['sha256']
    result = {
        'audited_at': datetime.datetime.now().astimezone().isoformat(),
        'device': 'HA29QMVJ', 'api': 35, 'config_restored': True, 'armed': False,
        'agent_processes': agents, 'app_services': services, 'overlay_permission': overlay_permission,
        'notifications_restored_unrequested': True, 'captures_retained': len(status['captures']),
        'notification_permission': notification_permission,
        'backups_verified': len(entries), 'backup_bytes': sum(entry['size'] for entry in entries.values()),
        'deleted_verified_fixtures': [entry['source'] for entry in fixtures],
        'unfinished_parts': [], 'unfinished_root_jobs': [], 'action_readers': [],
        'installed_apk_sha256': apk_hash, 'module_files': module_files,
        'root_jobs': root_jobs, 'app_jobs': app_jobs,
        'checks_passed': True,
    }
    save_json(LOCAL / 'final-audit.json', result)
    save_json(LOCAL / 'final-status.json', status)
    print(f'AUDIT PASS: {len(status["captures"])} captures retained; {len(entries)} backups verified; APK/module bytes match')
    return result


def package(audited):
    report = REPO / 'docs/VALIDATION_0.5.0.md'
    assert report.is_file(), 'Write the validation report before packaging'
    RELEASE.mkdir(parents=True, exist_ok=True)
    artifacts = {
        'parasite_v0.5.0.zip': LOCAL / 'parasite_v0.5.0.zip',
        'parasite.apk': REPO / 'app/build/app/outputs/flutter-apk/app-release.apk',
        'rdoc-capture': REPO / 'module/bin/rdoc-capture',
        'rdoc-trigger': REPO / 'module/bin/rdoc-trigger',
        'libVkLayer_GLES_RenderDoc.so': REPO / 'tools/libVkLayer_GLES_RenderDoc_patched.so',
        'VALIDATION_0.5.0.md': report,
        'APP.md': REPO / 'docs/APP.md',
        'MODULE.md': REPO / 'docs/MODULE.md',
        'TODO.md': REPO / 'docs/TODO.md',
        'TARGET_ENDFIELD_2026-09-30.md': REPO / 'docs/TARGET_ENDFIELD_2026-09-30.md',
    }
    for name, source in artifacts.items():
        shutil.copy2(source, RELEASE / name)
    evidence = RELEASE / 'evidence'
    evidence.mkdir(exist_ok=True)
    names = [
        'final-audit.json', 'final-status.json', 'module-validation.json', 'overlay-acceptance.json',
        'export-recovery.json', 'export-retry.json', 'agent-concurrency.json', 'action-validation.json',
        'action-idle.log', 'enospc.log', 'history-replay.log', 'new-replay.log',
        'history.jpg', 'history.png', 'new.png', 'apk-signature.txt',
        'overlay-portrait-final.png', 'overlay-landscape-final.png', 'share.png',
        'api2-ui.json', 'app-import-invalid.txt', 'app-import-valid.txt', 'wrongarch.log',
        'overlay-readback.txt', 'app-diagnostics.txt', 'webui-agent-app-status.json',
    ]
    for name in names:
        shutil.copy2(LOCAL / name, evidence / name)
    for name in (
        'branding-app.png', 'branding-webui.png', 'branding-app-ui.json',
        'control-validation.json', 'status-timing-before.json', 'control-ui-validation.json',
        'control-app-agent.log', 'control-app-armed.png', 'control-app-disarmed.png',
        'control-app-armed-pending.png', 'control-app-disarmed-pending.png',
        'control-app-armed-ui.json', 'control-app-disarmed-ui.json',
        'control-webui-armed.png', 'control-webui-disarmed.png',
        'control-webui-armed-pending.png', 'control-webui-disarmed-pending.png',
        'app-picker-validation.json', 'picker-native.log', 'picker-reported.png', 'picker-before.png', 'picker-after.png',
        'picker-search-label.png', 'picker-search-package.png',
        'picker-after-ui.json', 'picker-search-label-ui.json', 'picker-search-package-ui.json',
        'prior-full-audit.json', 'prior-full-status.json',
    ):
        if (LOCAL / name).is_file():
            shutil.copy2(LOCAL / name, evidence / name)
    shutil.copy2(BACKUP / 'manifest.json', evidence / 'backup-manifest.json')
    target_evidence = LOCAL / 'endfield'
    if target_evidence.is_dir():
        destination = evidence / 'endfield'
        destination.mkdir(exist_ok=True)
        for path in target_evidence.iterdir():
            if path.is_file() and path.suffix in ('.json', '.txt', '.log', '.png', '.sh'):
                shutil.copy2(path, destination / path.name)
    build_info = {
        'module_version': 'v0.5.0', 'module_api': 3, 'app_version': '0.2.0+2',
        'display_name': 'Parasite', 'apk_filename': 'parasite.apk',
        'device_audit_at': audited['audited_at'], 'device': 'HA29QMVJ', 'android_api': 35,
        'device_audit_scope': audited.get('audit_scope', 'full-acceptance'),
        'renderdoc_source_head': subprocess.check_output(['git', '-C', r'D:\Projects\renderdoc', 'rev-parse', 'HEAD'], text=True).strip(),
        'parasite_source_head': subprocess.check_output(['git', '-C', str(REPO), 'rev-parse', 'HEAD'], text=True).strip(),
        'source_changes': {
            'parasite_dirty': bool(subprocess.check_output(['git', '-C', str(REPO), 'status', '--porcelain'], text=True).strip()),
            'renderdoc_dirty': bool(subprocess.check_output(['git', '-C', r'D:\Projects\renderdoc', 'status', '--porcelain'], text=True).strip()),
        },
        'renderdoc_layer_source_baseline': 'dba8fba01dd148b6f1386b750a1f9c1f8f3c0e8c',
        'layer_embedded_cached_build_label': '61ebb9577097247ae1ff249482906970300a9750',
        'layer_build_id': '7f4f95c64e39398c63bb1a1aa46d54a377f291f1',
        'helper_build_id': '0bcc77bb651d5826bf45ea0b53d81f4416e5452a',
        'symbols_path': '/home/danny/build-android-arm64/lib/libVkLayer_GLES_RenderDoc.so.dbg',
        'symbols_sha256': 'f318f01ecfb94009269a056a20a3ad816566cc9b22896eaf969d8499bb213683',
        'signing_cert_sha256': '4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc',
        'native_toolchain': 'Android NDK r16b / arm64-v8a / API 23 / clang / libc++_static',
        'frame_generation': 'disabled as requested; optical-flow/stale-handle TODOs retained',
        'backup_root': str(BACKUP),
    }
    save_json(RELEASE / 'BUILD_INFO.json', build_info)
    readme = """# Parasite v0.5.0 / App 0.2.0+2

Parasite 的全称为 RDC Parasite，界面、安装后的应用名及 APK 使用短名称。

在 KernelSU 管理器安装 parasite_v0.5.0.zip；模块更新保留原 config.sh。
APK 使用原 release keystore 签名，可覆盖安装并保留 App 数据：

    adb -s HA29QMVJ install -r parasite.apk

本机实测版本已经部署，无需重复安装或重启设备。更换目标前解除附加。
手机导出在 Download/RDCParasite，原游戏 RDC 保留。
rdoc-capture、rdoc-trigger 和层 SO 也包含在模块 ZIP 中；须配套使用。
SHA256SUMS.txt 覆盖本目录及 evidence 下的文件；BUILD_INFO.json 记录来源与签名。
验证结果和限制见 VALIDATION_0.5.0.md；PNG、日志、任务状态、备份清单在 evidence/。
完整 RDC 备份保留在 E:\\Download\\RDCParasite\\20260930-implementation，不重复打入交付包。
符号文件留在 BUILD_INFO.json 所列 WSL 路径；交付包不包含签名私钥。
"""
    if audited.get('audit_scope') == 'app-picker-update':
        readme += "\n本次 App 查询修复保持测试前的附加状态；final-audit.json 记录本次审计范围。\n搜索证据在 evidence/app-picker-validation.json，先前完整验收保留在 evidence/prior-full-audit.json。\n"
    if audited.get('audit_scope') == 'endfield-vulkan-update':
        readme += "\n本次修复终末地 Unity 的 Vulkan 全局入口查询，已部署新 SO，APK 保持原签名和数据。\n终末地 App 按钮截帧、层 overlay，以及终末地 / 异环新 RDC 完整回放通过。\n当前目标和附加状态已恢复；证据见 TARGET_ENDFIELD_2026-09-30.md 及 evidence/endfield/。\n新增 RDC 备份在 E:\\Download\\RDCParasite\\20260930-endfield，原 RDC 全部保留。\n"
    (RELEASE / 'README.md').write_text(readme, encoding='utf8', newline='\n')
    files = sorted(path for path in RELEASE.rglob('*') if path.is_file() and path.name != 'SHA256SUMS.txt')
    sums = ''.join(f'{sha256(path)}  {path.relative_to(RELEASE).as_posix()}\n' for path in files)
    (RELEASE / 'SHA256SUMS.txt').write_text(sums, encoding='utf8', newline='\n')
    print(f'PACKAGE PASS: {len(files)} hashed files in {RELEASE}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--audit-only', action='store_true')
    args = parser.parse_args()
    audited = audit()
    if not args.audit_only:
        package(audited)
