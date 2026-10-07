"""Exercise all four action selections with real evdev volume-key events on HA29QMVJ."""
import json
import re
import subprocess
import time
from pathlib import Path
from validate_export_recovery import ADB, adb, root, SH

def key(up):
    device, code = ('event0', 115) if up else ('event2', 114)
    path = '/dev/input/' + device
    root(f'sendevent {path} 1 {code} 1; sendevent {path} 0 0 0; '
         f'sendevent {path} 1 {code} 0; sendevent {path} 0 0 0')

def menu(index):
    p = subprocess.Popen(ADB + ['shell', "su -c 'sh /data/adb/modules/parasite/action.sh'"],
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding='utf8')
    output = p.stdout.readline() + p.stdout.readline()
    for _ in range(index):
        time.sleep(1)
        key(True)
        output += p.stdout.readline()
    time.sleep(1)
    key(False)
    remainder, _ = p.communicate(timeout=15)
    assert p.returncode == 0, output + remainder
    return output + remainder

if __name__ == '__main__':
    volume = int(re.search(r'volume is (\d+)', adb('shell', 'cmd', 'media_session', 'volume', '--stream', '3', '--get'))[1])
    result = {}
    try:
        result['arm'] = menu(2)
        assert json.loads(root(SH + ' status'))['armed']
        result['disarm'] = menu(3)
        assert not json.loads(root(SH + ' status'))['armed']
        result['stop'] = menu(1)
        assert root(SH + ' agent status') == 'not running'
        result['start'] = menu(0)
        assert 'running' in root(SH + ' agent status')
    finally:
        root(SH + ' disarm')
        root(SH + ' agent start')
        adb('shell', 'cmd', 'media_session', 'volume', '--stream', '3', '--set', str(volume))
    Path('local/action-validation.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf8')
    print('PASS: action arm / disarm / stop / start; media volume restored')
