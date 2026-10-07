"""Inject an unavailable copy tool, verify export failure/cleanup, then retry from the UI."""
import json
import shlex
import subprocess
import time
from pathlib import Path
from validate_export_recovery import adb, root, read, FILES

TOOL = '/data/adb/modules/parasite/bin/rdoc-capture'

def latest():
    return root(f'ls -t {FILES}/*.json | head -1')

def terminal(path):
    for _ in range(30):
        state = read(path)
        if state['state'] in ('done', 'error', 'cancelled'):
            return state
        time.sleep(1)
    raise RuntimeError('export did not finish')

if __name__ == '__main__':
    result = {}
    adb('shell', 'input', 'tap', '714', '2897')
    time.sleep(2)
    assert root(f'[ ! -e {TOOL}.validation-hold ] && echo ready') == 'ready'
    root(f'mv {TOOL} {TOOL}.validation-hold')
    try:
        subprocess.run(['python', 'scripts/adb_ui.py', '导出到 Download', '--index', '0'], check=True)
        time.sleep(1)
        result['failed'] = terminal(latest())
        assert result['failed']['state'] == 'error', result
    finally:
        root(f'mv {TOOL}.validation-hold {TOOL}')
    time.sleep(2)
    part = shlex.quote(result['failed']['part'])
    result['cleanup'] = root(f'[ ! -f {part} ] && echo cleaned')
    assert result['cleanup'] == 'cleaned', result
    subprocess.run(['python', 'scripts/adb_ui.py', '重试导出', '--index', '0'], check=True)
    time.sleep(1)
    result['retried'] = terminal(latest())
    Path('local/export-retry.json').write_text(json.dumps(result, indent=2), encoding='utf8')
    assert result['retried']['state'] == 'done', result
    assert result['retried']['sha256'] == '238984454df0433afb8705ff0822a19e5c4b0f7e3cc71853a4076123210e7eac', result
    print('PASS: error cleaned up; UI retry succeeded with matching hash')
