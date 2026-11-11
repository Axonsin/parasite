"""Static contract checks for the repair-install feature (no device needed).

Run from the repo root:  python scripts/validate_repair_install.py
Covers: dispatcher wiring, agent status-dirty scoping, capabilities flags, worker phase
machine, state.json contract, arm error code, and shell syntax of every touched script.
"""
import json, pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
BIN = ROOT / 'module' / 'bin'
CHECKS = []


def check(name, ok, detail=''):
    CHECKS.append((name, bool(ok), detail))
    print(('PASS ' if ok else 'FAIL ') + name + (f'  ({detail})' if detail and not ok else ''))
    return ok


def read(rel):
    return (ROOT / rel).read_text(encoding='utf-8', errors='replace')


def arb_value(locale, key):
    """User-visible copy now lives in the ARB tables; the zh table keeps the original wording."""
    return json.loads(read(f'app/lib/l10n/app_{locale}.arb')).get(key)


def sh_n(rel):
    path = ROOT / rel
    for sh in (r'C:\Program Files\Git\bin\sh.exe', 'sh', 'bash'):
        try:
            r = subprocess.run([sh, '-n', str(path)], capture_output=True, timeout=30)
            return r.returncode == 0, r.stderr.decode('utf8', 'replace').strip()
        except (OSError, subprocess.TimeoutExpired):
            continue
    return False, 'no shell available'


rdoc = read('module/bin/rdoc.sh')
repair = read('module/bin/rdoc-repair.sh')
worker = read('module/bin/rdoc-repair-worker.sh')
agent = read('module/bin/rdoc-agent.sh')
deploy = read('module/bin/rdoc-deploy.sh')
platform = read('module/bin/rdoc-platform.sh')
uninstall = read('module/uninstall.sh')
parasite = read('app/lib/parasite.dart')
main_dart = read('app/lib/main.dart')

# dispatcher and sourcing
check('rdoc.sh dispatches repair', re.search(r"repair\) shift; cmd_repair", rdoc) is not None)
check('rdoc.sh sources rdoc-repair.sh', 'bin/rdoc-repair.sh' in rdoc)
check('repair-start holds the operation lock',
      re.search(r"repair:start\|", rdoc) is not None and '_lock=$DATADIR/operation.lock' in rdoc)
# The usage block lists the repair command family (`repair start|status|cancel|cleanup`); it used
# to spell out a single `repair start PKG` example, so match the family line instead.
check('usage mentions repair', re.search(r'repair start\|status\|cancel\|cleanup', rdoc) is not None)

# capabilities + probe fields
check('overview embeds the install probe', 'install_probe_json "$ACTIVE_TARGET"' in rdoc)
check('status targets embed the install probe', 'install_probe_json "$pkg"' in rdoc)

# arm failure readability
check('arm fails fast with install_incremental', 'ERROR: install_incremental:' in rdoc)
check('arm probes lib dir writability', '.parasite-probe' in rdoc)
check('arm refuses while a repair job runs', 'repair_active' in deploy)

# agent dirty-list scoping: repair status must not invalidate the status cache
dirty = [line for line in agent.splitlines() if 'status-dirty' in line]
check('agent dirty list excludes repair status',
      any('repair:start|repair:cancel' in line for line in dirty) and
      not any(re.search(r'\brepair\)', line) for line in dirty))

# repair command family + state machine contract
for fn in ['cmd_repair_start "$@"', 'cmd_repair_status "$@"', 'cmd_repair_cancel "$@"', 'cmd_repair_cleanup']:
    check(f'cmd_repair dispatches {fn.split()[0]}', fn in repair)
phases = ['preparing', 'stopping', 'extracting', 'installing', 'verifying', 'spoofing', 'booting', 'done', 'error', 'cancelled']
worker_and_repair = worker + repair
for phase in phases:
    # worker passes states as bare set_state args; the JSON spelling lives in state writers
    check(f'worker state {phase} present',
          f'"{phase}"' in worker_and_repair or re.search(rf'set_state {phase}\b', worker) is not None)
for code in ['extract_failed', 'install_create_failed', 'install_write_failed', 'install_failed:', 'verify_failed', 'spoof_failed', 'spoof_unsupported']:
    check(f'worker error code {code}', code in worker or code in repair)
check('repair-start rejects non-incremental targets', 'repair_not_needed' in repair)
check('repair-start rejects when out of space', 'repair_no_space' in repair)
check('repair-start verifies abx tools before spoofing', 'abx2xml' in repair and 'xml2abx' in repair)
check('spoof is planned for every PairIP target (source may flip on reinstall)',
      '[ "$REPAIR_PAIRIP" = 1 ] && [ "$REPAIR_INSTALLER"' not in repair and '"$REPAIR_PAIRIP" = 1 ]; then' in repair)
check('packages.xml backup before the swap', 'packages.xml.bak-' in worker and 'backups' in worker)
check('spoof writes the four store fields', 'installerUid' in worker and 'installInitiator' in worker and 'packageSource' in worker)
check('fail() keeps a last-resort wholesale restore (pre-revert window only)',
      worker.count('cp "$_bak" /data/system/packages.xml') >= 1)
check('targeted rollback disables the wholesale restore', worker.count('_swapped=0') >= 2)
check('worker re-probes the installer after the commit', '_post_inst' in worker and 'install-create' not in worker.split('_post_inst')[0].split('installing')[0])
check('framework is stopped before packages.xml is read',
      worker.index('_fw_down=1') < worker.index('cp /data/system/packages.xml "$_bak"'))
check('stop waits for a verified system_server exit', 'grep -q system_server && return 1' in worker)
check('rollback reverts only the target tag from the backup', '_orig_attrs' in worker and 'packages.revert' in worker)
check('package names are matched literally (index/substr), never as regex',
      'index($0, needle)' in worker and '$0 ~ ("<package name' not in worker)
check('awk edits abort unless exactly one tag matched', worker.count('exit n == 1 ? 0 : 1') >= 2)
_ra = repair.split('repair_active() {')[1].split('\n}')[0]
check('repair gate self-heals dead workers', 'pid_record_alive' in _ra and 'worker_died' in _ra)
check('rollback reads the decoded pre-swap copy, not the binary backup',
      'index($0, needle) { print; exit }' in worker)
check('package tags are matched by name only (no attribute-order dependency)', 'codePath=' not in worker)
check('pairip unknown reaches the app',
      'pairip_unknown' in repair and 'pairipUnknown' in parasite and 'probe.pairipUnknown' in main_dart)
check('mark_dirty clears the probe cache',
      'install-probe.cache' in worker.split('mark_dirty() {')[1].split('}')[0])
check('pairip is re-verified on the extracted copy', 'grep -q -a -m1 pairip "$TMPD/base.apk"' in worker and 'probe_failed' in worker)
check('precheck aborts on an unreadable apk', 'probe_failed' in repair and 'REPAIR_PAIRIP_UNKNOWN' in repair)
check('every post-stop error path restarts the framework',
      re.search(r'fail\(\) \{[\s\S]*?_fw_down', worker) is not None and 'start' in worker.split('fail() {')[1].split('cancelled()')[0])
check('cancel checkpoints stay before the install session',
      worker.count('cancelled && finish_cancel') == 3 and
      worker.rindex('cancelled && finish_cancel') < worker.index('pm install-create'))
check('failed install writes abandon the session', 'install-abandon' in worker)
check('disarm failure aborts the repair', 'fail disarm_failed' in worker)
check('worker marks status dirty after real changes', 'mark_dirty' in worker)
check('worker releases lock fds at spawn', '6>&- 7>&- 8>&- 9>&-' in repair)
check('uninstall refuses a live repair worker', 'rdoc-repair-worker.sh' in uninstall)
check('pm gets the Binder output wrapper', '_pm_binary' in platform)

# app contract
flat_parasite = re.sub(r'\s+', ' ', parasite)
agent_kotlin = read('app/android/app/src/main/kotlin/com/rdcparasite/console/AgentClient.kt')
check('Dart parses the install probe', 'InstallState.fromMap' in parasite and "fs.startsWith('incremental')" in parasite)
check('Dart issues repair start/status/cancel',
      all(t in flat_parasite for t in ["'repair', 'start'", "'repair', 'status'", "'repair', 'cancel'"]))
check('agent treats repair status as read-only', 'listOf("repair", "status")' in agent_kotlin)
check('poll loop recovers from transport failures', 'failures >= 3' in main_dart)
check('arm fallback refreshes the clobbered probe',
      main_dart.index('repairNeeded = true') < main_dart.index('await _refreshAfterMutation()', main_dart.index('repairNeeded = true')))
check('repair banner falls back to a synthetic probe', 'const InstallState(fs: \'incremental-fs\')' in main_dart)
check('polling liveness is a separate flag with a final refresh',
      '_repairPolling' in main_dart and 'if (!detached)' in main_dart and '_repairPolling = false' in main_dart)
check('dialog warns on unknown pairip status', 'pairipUnknown' in main_dart and 'install.pairip || pairipUnknown' in main_dart)
check('arm precheck offers the repair dialog', 'showRepairConfirmDialog' in main_dart and '_onArmPressed' in main_dart)
check('arm fallback detects install_incremental', 'install_incremental' in main_dart)
check('app re-attaches to a running job after relaunch', 'checkRepairJob' in main_dart)
check('detail rows show the probe',
      'l10n.appDetailInstaller' in main_dart and 'l10n.appDetailPairip' in main_dart
      and arb_value('zh', 'appDetailInstaller') == '安装来源'
      and arb_value('zh', 'appDetailPairip') == 'PairIP 校验')

# shell syntax
for rel in ['module/bin/rdoc.sh', 'module/bin/rdoc-repair.sh', 'module/bin/rdoc-repair-worker.sh',
            'module/bin/rdoc-platform.sh', 'module/bin/rdoc-agent.sh', 'module/bin/rdoc-deploy.sh',
            'module/uninstall.sh']:
    ok, detail = sh_n(rel)
    check(f'sh -n {rel}', ok, detail)

failed = [name for name, ok, _ in CHECKS if not ok]
print(f'\n{len(CHECKS) - len(failed)}/{len(CHECKS)} checks passed')
sys.exit(1 if failed else 0)
