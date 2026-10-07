"""Audit an App-only update against the saved user state, optionally refresh the release.

Run after collecting picker UI evidence. Does not arm, disarm, select targets or delete files.
The earlier full acceptance audit is retained when publishing this narrower update.
"""
import argparse
import datetime
import hashlib
import json
import re
import shlex
import shutil
import zipfile

from finalize_release import LOCAL, MODULE, REPO, adb, package, root, save_json, sha256, SH


def audit():
    before = json.loads((LOCAL / 'picker-baseline-status.json').read_text(encoding='utf8'))
    current = json.loads(root(SH + ' status'))
    for key in ('config', 'armed', 'props', 'targets', 'captures', 'layer', 'agent'):
        assert current[key] == before[key], f'User state changed: {key}'
    config = root('cat /data/adb/parasite/config.sh')
    assert config == (LOCAL / 'picker-baseline-config.sh').read_text(encoding='utf8').strip()
    permissions = adb('shell', 'dumpsys', 'package', 'com.rdcparasite.console')
    assert 'android.permission.QUERY_ALL_PACKAGES' not in permissions
    apk_hash = sha256(REPO / 'app/build/app/outputs/flutter-apk/app-release.apk')
    installed = adb('shell', 'pm', 'path', 'com.rdcparasite.console').splitlines()[0].removeprefix('package:')
    assert root('sha256sum ' + shlex.quote(installed)).split()[0] == apk_hash
    signature = (LOCAL / 'apk-signature.txt').read_text(encoding='utf-8-sig')
    assert '4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc' in signature

    # Logs must show repeated fresh queries in the same App process.
    log = adb('logcat', '-d', '-s', 'ParasiteApps')
    (LOCAL / 'picker-native.log').write_text(log, encoding='utf8')
    queries = re.findall(r'\d\d:\d\d:\d\d\.\d+\s+(\d+)\s+\d+\s+I ParasiteApps: Launcher query: (\d+) activities, (\d+) packages', log)
    assert len(queries) >= 2 and queries[-1][0] == queries[-2][0]
    assert int(queries[-1][2]) > 1
    searches = []
    for kind, expected in [('label', 'com.follow.clash'), ('package', before['config']['active_target'])]:
        tree = json.loads((LOCAL / f'picker-search-{kind}-ui.json').read_text(encoding='utf8'))
        text = next(n['text'] for n in tree if n.get('class') == 'android.widget.EditText')
        matches = [n['content-desc'] for n in tree if n.get('clickable') == 'true' and expected in n.get('content-desc', '')]
        assert matches, f'No search result for {kind}'
        searches.append({'kind': kind, 'query': text, 'matches': matches})

    # This update changes only the App; keep the installed module paired with its ZIP.
    module_files = {}
    with zipfile.ZipFile(LOCAL / 'parasite_v0.5.0.zip') as bundle:
        for name in bundle.namelist():
            if name.endswith('/') or name in ('module.prop', 'customize.sh'):
                continue
            source = REPO / 'module' / name
            if name == 'tools/libVkLayer_GLES_RenderDoc.so':
                source = REPO / 'tools/libVkLayer_GLES_RenderDoc_patched.so'
            digest = sha256(source)
            assert hashlib.sha256(bundle.read(name)).hexdigest() == digest
            actual = root('sha256sum ' + shlex.quote(MODULE + '/' + name)).split()[0]
            assert actual == digest, name
            module_files[name] = {'sha256': digest, 'device_sha256': actual}
    result = {
        'audited_at': datetime.datetime.now().astimezone().isoformat(),
        'audit_scope': 'app-picker-update', 'device': 'HA29QMVJ',
        'installed_apk_sha256': apk_hash, 'checks_passed': True,
        'config_preserved': True, 'state_preserved': True, 'armed': current['armed'],
        'captures_retained': len(current['captures']), 'module_files': module_files,
        'launcher_queries': queries, 'searches': searches,
        'query_all_packages_requested': False,
        'state_restoration_note': 'An initial loading layout shifted a test tap onto disarm; baseline arming was restored and all live fields compared before packaging.',
        'prior_full_audit': 'prior-full-audit.json',
    }
    save_json(LOCAL / 'app-picker-validation.json', result)
    print(f'PASS: {queries[-1][2]} launcher packages; label/package search; state and {len(current["captures"])} captures preserved')
    return result, current


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package-release', action='store_true')
    args = parser.parse_args()
    result, current = audit()
    if args.package_release:
        previous = json.loads((LOCAL / 'final-audit.json').read_text(encoding='utf8'))
        if previous.get('audit_scope') != 'app-picker-update':
            shutil.copy2(LOCAL / 'final-audit.json', LOCAL / 'prior-full-audit.json')
            shutil.copy2(LOCAL / 'final-status.json', LOCAL / 'prior-full-status.json')
        save_json(LOCAL / 'final-audit.json', result)
        save_json(LOCAL / 'final-status.json', current)
        package(result)
