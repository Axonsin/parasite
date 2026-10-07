"""Verify real arm/disarm replies and timing; retain captures and restore config."""
import json
import shlex
import subprocess
import time
from pathlib import Path
from validate_export_recovery import ADB, SH, root


def control(operation):
    start = time.perf_counter()
    response = subprocess.run(ADB + ['shell', 'su -c ' + shlex.quote(SH + ' control ' + operation)],
                              capture_output=True, text=True, encoding='utf8')
    body = json.loads(response.stdout)
    return {'operation': operation, 'seconds': round(time.perf_counter() - start, 3),
            'exit_code': response.returncode, 'response': body}


if __name__ == '__main__':
    before = json.loads(root(SH + ' status'))
    assert not before['armed'] and before['agent']['running'], 'Start from disarmed baseline'
    baseline = root('cat /data/adb/parasite/config.sh')
    root('cp /data/adb/parasite/config.sh /data/local/tmp/parasite-control-config.sh')
    checks = []
    try:
        armed = control('arm'); checks.append(armed)
        assert armed['exit_code'] == armed['response']['code'] == 0
        assert armed['response']['state']['armed'] is True
        assert armed['response']['state']['props']['enable_gpu_debug_layers'] == '1'
        disarmed = control('disarm'); checks.append(disarmed)
        assert disarmed['exit_code'] == 0 and disarmed['response']['state']['armed'] is False
        assert disarmed['response']['state']['props']['enable_gpu_debug_layers'] == '0'
        root(SH + ' set so_file parasite-missing-validation.so')
        failed = control('arm'); checks.append(failed)
        assert failed['exit_code'] == failed['response']['code'] != 0
        assert failed['response']['state']['armed'] is False
    finally:
        root('cp /data/local/tmp/parasite-control-config.sh /data/adb/parasite/config.sh')
        root(SH + ' disarm')
    after = json.loads(root(SH + ' status'))
    assert after['captures'] == before['captures']
    assert root('cat /data/adb/parasite/config.sh') == baseline
    assert not after['armed'] and after['agent']['running']
    timing_path = Path('local/status-timing-before.json')
    result = {'before_status_timing': json.loads(timing_path.read_text(encoding='utf8')) if timing_path.is_file() else None,
              'checks': checks, 'captures_preserved': len(after['captures']),
              'config_restored': True, 'armed': False}
    Path('local').mkdir(exist_ok=True)
    Path('local/control-validation.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf8')
    print('PASS: real control replies, failure state, captures/config preserved')
    print([(check['operation'], check['seconds']) for check in checks])
