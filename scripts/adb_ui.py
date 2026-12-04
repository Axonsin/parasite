"""Small ADB UI helper: coordinates always come from the live accessibility tree."""
import argparse
import json
import os
import re
import subprocess
import xml.etree.ElementTree as ET

_serial = os.environ.get('ANDROID_SERIAL')
ADB = ['adb'] + (['-s', _serial] if _serial else [])
def adb(*args):
    return subprocess.check_output(ADB + list(args))

def nodes():
    adb('shell', 'uiautomator', 'dump', '/data/local/tmp/parasite-ui.xml')
    data = adb('shell', 'cat', '/data/local/tmp/parasite-ui.xml')
    return [n.attrib for n in ET.fromstring(data).iter('node')]

if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('text', nargs='?')
    p.add_argument('--contains', action='store_true')
    p.add_argument('--index', type=int, default=0)
    a = p.parse_args()
    tree = nodes()
    if not a.text:
        print(json.dumps([n for n in tree if n.get('text') or n.get('content-desc')], ensure_ascii=True, indent=2))
    else:
        matches = [n for n in tree if any(a.text in n.get(k, '') if a.contains else a.text == n.get(k, '') for k in ('text', 'content-desc'))]
        if not matches:
            raise SystemExit('No UI match')
        # Prefer a clickable exact child rather than a larger semantics container.
        clickable = [n for n in matches if n.get('clickable') == 'true']
        n = (clickable or matches)[a.index]
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', n['bounds']))
        adb('shell', 'input', 'tap', str((x1 + x2)//2), str((y1 + y2)//2))
        print(json.dumps(n, ensure_ascii=True))
