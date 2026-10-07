"""Audit the Endfield Vulkan fix and preserved device state; never delete captures.

Run after collecting local/endfield evidence and restoring its before-config.sh.
--package-release publishes this scoped audit alongside earlier full acceptance evidence.
"""
import argparse
import datetime
import hashlib
import json
import re
import shlex
import shutil
import zipfile

from finalize_release import BACKUP, LOCAL, MODULE, REPO, SH, adb, package, root, save_json, sha256

EVIDENCE = LOCAL / 'endfield'
NEW_BACKUP = BACKUP.with_name('20260930-endfield')


def audit():
    before = json.loads((EVIDENCE / 'before-status.json').read_text(encoding='utf8'))
    current = json.loads(root(SH + ' status'))
    for key in ('config', 'armed', 'props', 'agent'):
        assert current[key] == before[key], f'User state changed: {key}'
    assert root('cat /data/adb/parasite/config.sh') == (EVIDENCE / 'before-config.sh').read_text(encoding='utf8').strip()
    expected_layer = sha256(REPO / 'tools/libVkLayer_GLES_RenderDoc_patched.so')
    assert current['layer']['sha256'] == expected_layer
    assert current['targets'][0]['deployed_sha'] == expected_layer
    for key in ('package', 'installed', 'libdir', 'deployed', 'pid'):
        assert current['targets'][0][key] == before['targets'][0][key], key
    assert not root('pidof com.hottagames.yh.laohu || true')
    assert current['config']['active_target'] == 'com.hypergryph.endfield'

    before_trigger = (EVIDENCE / 'before-trigger.txt').read_text(encoding='utf8')
    after_trigger = (EVIDENCE / 'gipa-trigger.txt').read_text(encoding='utf8')
    assert 'NO_CAPTURE' in before_trigger and 'CAPTURE /' in after_trigger
    layer_log = (EVIDENCE / 'gipa-logcat.txt').read_text(encoding='utf8')
    assert "VKINJECT: injecting VK_LAYER_RENDERDOC_Capture app='Endfield' engine='Unity'" in layer_log
    assert 'Initialised capture layer in Vulkan instance.' in layer_log
    assert 'Fatal signal' not in layer_log
    app_log = (EVIDENCE / 'app-trigger-agent.log').read_text(encoding='utf8')
    requests = re.findall(r'(\d\d:\d\d:\d\d\.\d+) .*request (\S+) trigger', app_log)
    start, request_id = requests[-1]
    match = re.search(r'(\d\d:\d\d:\d\d\.\d+) .*response ' + re.escape(request_id) + r' exit=0', app_log)
    assert match, 'App trigger did not receive success'
    parse = lambda value: datetime.datetime.strptime(value, '%H:%M:%S.%f')
    seconds = (parse(match[1]) - parse(start)).total_seconds()
    assert f'id={request_id} exit=0' in (EVIDENCE / 'root-agent.log').read_text(encoding='utf8')
    assert len(current['captures']) == 2

    replays = {}
    for name in ('replay', 'nte-replay'):
        log = (EVIDENCE / (name + '.log')).read_text(encoding='utf8')
        assert 'REPLAY_VERIFIED' in log and 'REPLAY_TEXTURE ' in log
        events = re.findall(r'REPLAY_EVENT (\d+)', log)
        assert len(events) == 3 and len(set(events)) == 3
        image = EVIDENCE / (name + '.png')
        assert image.read_bytes()[:8] == b'\x89PNG\r\n\x1a\n' and image.stat().st_size > 1000
        replays[name] = {'events': events, 'png_sha256': sha256(image), 'log': log.strip()}

    manifest = json.loads((NEW_BACKUP / 'manifest.json').read_text(encoding='utf8'))
    assert len(manifest['files']) == 3
    for entry in manifest['files']:
        assert entry['verified'] and sha256(entry['backup']) == entry['sha256'] == entry['device_sha256']
        assert root('sha256sum ' + shlex.quote(entry['source'])).split()[0] == entry['sha256']
    shutil.copy2(NEW_BACKUP / 'manifest.json', EVIDENCE / 'backup-manifest.json')
    original = json.loads((BACKUP / 'manifest.json').read_text(encoding='utf8'))
    retained = [entry for entry in original['files'] if entry['package'] == 'com.hottagames.yh.laohu']
    assert len(retained) == 22
    for entry in retained:
        stat = root('stat -c "%s %Y" ' + shlex.quote(entry['source']))
        assert tuple(map(int, stat.split())) == (entry['size'], entry['mtime']), entry['source']

    module_files = {}
    with zipfile.ZipFile(LOCAL / 'parasite_v0.5.0.zip') as bundle:
        for name in bundle.namelist():
            if name.endswith('/') or name in ('module.prop', 'customize.sh'):
                continue
            source = REPO / 'module' / name
            if name == 'tools/libVkLayer_GLES_RenderDoc.so':
                source = REPO / 'tools/libVkLayer_GLES_RenderDoc_patched.so'
            digest = sha256(source)
            assert hashlib.sha256(bundle.read(name)).hexdigest() == digest, name
            assert root('sha256sum ' + shlex.quote(MODULE + '/' + name)).split()[0] == digest, name
            module_files[name] = digest
    apk = sha256(REPO / 'app/build/app/outputs/flutter-apk/app-release.apk')
    installed = adb('shell', 'pm', 'path', 'com.rdcparasite.console').splitlines()[0].removeprefix('package:')
    assert root('sha256sum ' + shlex.quote(installed)).split()[0] == apk
    result = {
        'audited_at': datetime.datetime.now().astimezone().isoformat(),
        'audit_scope': 'endfield-vulkan-update', 'checks_passed': True,
        'device': 'HA29QMVJ', 'config_and_armed_state_preserved': True,
        'agent_pid_preserved': current['agent']['pid'], 'layer_sha256': expected_layer,
        'original_nte_captures_retained': len(retained),
        'new_captures_backed_up': manifest['files'], 'endfield_captures': len(current['captures']),
        'app_request_id': request_id, 'app_trigger_response_seconds': seconds,
        'replays': replays, 'installed_apk_sha256': apk, 'module_files': module_files,
        'test_games_stopped': True, 'prior_full_audit': 'prior-full-audit.json',
        'floating_window_permission': (EVIDENCE / 'floating-permission.txt').read_text(encoding='utf8').strip(),
    }
    save_json(EVIDENCE / 'validation.json', result)
    save_json(EVIDENCE / 'final-status.json', current)
    print(f'PASS: Unity injection, App trigger {seconds:.3f}s, two full replays, 3 verified backups, 22 original RDC retained')
    return result, current


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package-release', action='store_true')
    args = parser.parse_args()
    result, current = audit()
    if args.package_release:
        save_json(LOCAL / 'final-audit.json', result)
        save_json(LOCAL / 'final-status.json', current)
        package(result)
