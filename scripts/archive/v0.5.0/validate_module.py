"""Run API 3 device checks; restore config and disarm in a finally block. No RDC deletion."""
import json
from pathlib import Path
import shlex
import subprocess

ADB = ['adb', '-s', 'HA29QMVJ']
SH = '/data/adb/modules/parasite/bin/rdoc.sh'
EVIDENCE = Path(__file__).resolve().parents[1] / 'local/module-validation.json'
checks = []

def root(command, ok=True):
    result = subprocess.run(ADB + ['shell', 'su -c ' + shlex.quote(command)], capture_output=True, encoding='utf-8')
    if ok and result.returncode:
        raise RuntimeError(result.stdout + result.stderr)
    return result

def run(*args, ok=True):
    return root('sh ' + SH + ' ' + ' '.join(map(shlex.quote, args)), ok=ok)

def status():
    return json.loads(run('status').stdout)

def check(name, assertion):
    assert assertion, name
    checks.append({'check': name, 'passed': True})
    EVIDENCE.write_text(json.dumps(checks, indent=2), encoding='utf-8')
    print('PASS ' + name, flush=True)

if __name__ == '__main__':
    baseline = root('cat /data/adb/parasite/config.sh').stdout
    try:
        run('disarm')
        initial = status()
        check('API 3 / legacy config migration / complete settings', initial['api'] == 3 and
              initial['config']['active_target'] == initial['targets'][0]['package'] and
              all(k in initial['config'] for k in ('overlay', 'launch_activity', 'agent')))
        for key, values in {
            'settings_gate': ('0', '1'), 'force_debuggable': ('0', '1'), 'overlay': ('0', '1', 'unset'),
            'agent': ('0', '1'), 'trigger_wait': ('1', '90'), 'trigger_mode': ('socket', 'prop', 'auto'),
            'launch_activity': ('com.hottagames.yh.laohu/com.epicgames.ue4.GameActivity', '.GameActivity', '')
        }.items():
            for value in values:
                run('set', key, value)
                actual = status()['config'][key]
                check('readback ' + key + '=' + value, str(actual) == value)
        run('target-add', 'com.rdcparasite.console')
        run('select-target', 'com.rdcparasite.console')
        s = status()
        check('two targets / active selection', len(s['targets']) == 2 and s['config']['active_target'] == 'com.rdcparasite.console')
        run('select-target', 'com.hottagames.yh.laohu')
        run('arm')
        blocked = run('select-target', 'com.rdcparasite.console', ok=False)
        check('armed target switch rejected', blocked.returncode != 0 and status()['config']['active_target'] == 'com.hottagames.yh.laohu')
        check('armed import rejected', run('import-layer', '/data/adb/modules/parasite/tools/libVkLayer_GLES_RenderDoc.so', ok=False).returncode != 0)
        run('disarm')
        original = status()['layer']['sha256']
        for source in ('/system/bin/sh', '/apex/com.android.runtime/lib64/bionic/libc.so'):
            rejected = run('import-layer', source, ok=False)
            check('invalid/non-layer import rejected ' + source, rejected.returncode != 0 and status()['layer']['sha256'] == original)
        run('import-layer', '/data/adb/modules/parasite/tools/libVkLayer_GLES_RenderDoc.so')
        check('valid staged import / backup', status()['layer']['sha256'] == original and
              original in root('sha256sum /data/adb/modules/parasite/tools/libVkLayer_GLES_RenderDoc.so.backup').stdout)
        diagnostic = run('diagnostics').stdout.strip()
        text = root('cat ' + shlex.quote(diagnostic)).stdout
        check('diagnostics include settings version hash agent filtered logs', all(k in text for k in ('== status ==', '== config ==', 'v0.5.0', original, '== agent ==', '== layer log ==')))
        run('target-remove', 'com.rdcparasite.console')
        check('target removal keeps active game', len(status()['targets']) == 1)
    finally:
        run('disarm', ok=False)
        root('printf %s ' + shlex.quote(baseline) + ' > /data/adb/parasite/config.sh')
        run('agent', 'start')
        EVIDENCE.write_text(json.dumps(checks, indent=2), encoding='utf-8')
