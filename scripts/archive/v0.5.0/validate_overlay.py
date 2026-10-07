"""Acceptance on HA29QMVJ: derive panel clicks from fresh, actual native window bounds."""
import json
import re
import subprocess
import time
from pathlib import Path
from validate_export_recovery import adb, root, SH

def ui(text):
    subprocess.run(['python', 'scripts/adb_ui.py', text], check=True)

def logs():
    return adb('logcat', '-d', '-s', 'ParasiteOverlay')

def rect(label):
    found = re.findall(re.escape(label) + r' bounds=Rect\((\d+), (\d+) - (\d+), (\d+)\)', logs())
    assert found, label
    return tuple(map(int, found[-1]))

def tap(label):
    x1, y1, x2, y2 = rect('button=' + label)
    adb('shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2))
    time.sleep(1)

def screenshot(name):
    adb('shell', 'screencap', '-p', '/data/local/tmp/overlay-acceptance.png')
    adb('pull', '/data/local/tmp/overlay-acceptance.png', 'local/' + name)

if __name__ == '__main__':
    adb('shell', 'am', 'force-stop', 'com.hottagames.yh.laohu')
    adb('shell', 'am', 'force-stop', 'com.rdcparasite.console')
    adb('shell', 'am', 'start', '-n', 'com.rdcparasite.console/.MainActivity')
    time.sleep(6)
    adb('shell', 'input', 'tap', '1190', '2897')
    time.sleep(1)
    ui('开始')
    adb('shell', 'input', 'tap', '238', '2897')
    time.sleep(1)
    ui('启动悬浮窗')
    time.sleep(2)
    adb('shell', 'input', 'swipe', '102', '410', '102', '650', '400')
    adb('shell', 'input', 'tap', '102', '650')
    time.sleep(2)
    tap('刷新')
    time.sleep(3)
    before = rect('panel')
    x, y = before[0] + 200, before[1] + 50
    adb('shell', 'input', 'swipe', str(x), str(y), str(x+200), str(y+300), '500')
    time.sleep(2)
    after = rect('panel')
    # Injected swipes can end their last MOVE a few pixels before the final UP.
    assert abs(after[0]-before[0]-200) <= 3 and abs(after[1]-before[1]-300) <= 3, (before, after)
    tap('刷新')
    screenshot('overlay-portrait-final.png')
    tap('收起')
    adb('shell', 'input', 'tap', '102', '410')
    time.sleep(2)
    tap('武装')
    time.sleep(5)
    status = json.loads(root(SH + ' status'))
    assert status['armed'] and status['layer']['size'] == 29094528, status
    tap('启动')
    time.sleep(12)
    pid = root('pidof com.hottagames.yh.laohu')
    assert pid, 'game did not start'
    tap('刷新')
    screenshot('overlay-landscape-final.png')
    from PIL import Image
    dimensions = Image.open('local/overlay-landscape-final.png').size
    assert dimensions[0] > dimensions[1], dimensions
    bounds = rect('panel')
    assert 0 <= bounds[0] < bounds[2] <= dimensions[0] and 0 <= bounds[1] < bounds[3] <= dimensions[1], bounds
    tap('隐藏')
    assert root('pidof com.hottagames.yh.laohu') == pid, 'game process changed'
    adb('shell', 'am', 'start', '-n', 'com.rdcparasite.console/.MainActivity')
    time.sleep(3)
    adb('shell', 'input', 'tap', '1190', '2897')
    time.sleep(3)
    tree = subprocess.check_output(['python', 'scripts/adb_ui.py'], encoding='utf8')
    Path('local/log-game-final.json').write_text(tree, encoding='utf8')
    assert 'renderdoc' in tree.lower(), 'layer logs not visible in App'
    Path('local/overlay-final.log').write_text(logs(), encoding='utf8')
    Path('local/overlay-acceptance.json').write_text(json.dumps({
        'drag_before': before, 'drag_after': after, 'landscape_size': dimensions,
        'landscape_panel': bounds, 'game_pid': pid, 'armed_status': status,
        'checks': ['vertical bubble drag', 'header drag', 'refresh', 'collapse/reopen',
                   'arm', 'launch', 'rotation', 'hide', 'same game PID', 'App layer log']
    }, indent=2), encoding='utf8')
    print('PASS: portrait / landscape, drag / controls / game PID / App layer logs')
