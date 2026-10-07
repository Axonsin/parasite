"""Device acceptance: kill an App process with a queued user export, then verify recovery."""
import json
import shlex
import subprocess
import time
from pathlib import Path

ADB = ['adb', '-s', 'HA29QMVJ']
SH = 'sh /data/adb/modules/parasite/bin/rdoc.sh'
FILES = '/data/user/0/com.rdcparasite.console/files/captures/exports'

def adb(*args):
    return subprocess.check_output(ADB + list(args), encoding='utf8', errors='replace').strip()

def root(command):
    return adb('shell', 'su -c ' + shlex.quote(command))

def read(path):
    return json.loads(root('cat ' + shlex.quote(path)))

if __name__ == '__main__':
    result = {}
    root(SH + ' agent stop')
    try:
        subprocess.run(['python', 'scripts/adb_ui.py', '导出到 Download', '--index', '0'], check=True)
        time.sleep(1)
        path = root(f'ls -t {FILES}/*.json | head -1')
        result['before'] = read(path)
        assert result['before']['state'] == 'queued', result
        result['killed_pid'] = root('pidof com.rdcparasite.console')
        root('kill ' + result['killed_pid'])
    finally:
        root(SH + ' agent start')
    adb('shell', 'am', 'start', '-n', 'com.rdcparasite.console/.MainActivity')
    for _ in range(40):
        result['after'] = read(path)
        if result['after']['state'] in ('done', 'error', 'cancelled'):
            break
        time.sleep(2)
    result['agent'] = root(SH + ' agent status')
    result['after_pid'] = root('pidof com.rdcparasite.console')
    Path('local/export-recovery.json').write_text(json.dumps(result, indent=2), encoding='utf8')
    assert result['after']['state'] == 'done', result
    assert result['after']['id'] == result['before']['id'] == result['after']['rootJob'], result
    assert result['after']['sha256'] == '238984454df0433afb8705ff0822a19e5c4b0f7e3cc71853a4076123210e7eac', result
    print('PASS: same export ID recovered after process death; hash verified; original retained')
