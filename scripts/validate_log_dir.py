"""Static contract checks for the v0.12.0 log layout: all writers resolve the
app-visible dir, permissions allow MediaProvider to serve the files, the
storage-window fallback exists and the app can open the folder without root."""
import io, json, re, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
CHECKS = []
def check(name, condition):
    CHECKS.append((name, bool(condition)))
def text(rel):
    return io.open(ROOT / rel, encoding='utf-8').read()
def one(rel, pattern):
    m = re.search(pattern, text(rel), re.S)
    return m.group(1) if m else None
def arb_value(locale, key):
    """User-visible copy now lives in the ARB tables; the zh table keeps the original wording."""
    return json.loads(text('app/lib/l10n/app_%s.arb' % locale)).get(key)

LOGS = 'module/bin/rdoc-logs.sh'
logs = text(LOGS)
SHELL_DIR = re.search(r'LOG_DIR=\$\{RDOC_LOG_DIR:-([^}]+)\}', logs).group(1)
check('rdoc-logs.sh LOG_DIR literal is the app media lower path',
      SHELL_DIR == '/data/media/0/Android/media/com.rdcparasite.console/files/logs')
check('rdoc-logs.sh LOG_DIR_VIEW is the sdcard view',
      'LOG_DIR_VIEW=/sdcard/Android/media/com.rdcparasite.console/files/logs' in logs)
check('rdoc-logs.sh documents the 0755/0644 requirement', '0755/0644' in logs)
log_dir_fn = one(LOGS, r'log_dir\(\) \{(.*?)\n\}')
check('log_dir() prefers LOG_DIR and falls back to $DATADIR/logs',
      log_dir_fn is not None and 'mkdir -p "$LOG_DIR"' in log_dir_fn and '$DATADIR/logs' in log_dir_fn)
daily_fn = one(LOGS, r'daily_log\(\) \{(.*?)\n\}')
check('daily_log() resolves the dir via log_dir()', daily_fn is not None and '$(log_dir)' in daily_fn)
check('daily_log() creates new files without truncating then chmod 644',
      daily_fn is not None and ': >> "$_dl_file"' in daily_fn and 'chmod 644 "$_dl_file"' in daily_fn)

agent = text('module/bin/rdoc-agent.sh')
check('rdoc-agent.sh sources rdoc-logs.sh', 'rdoc-logs.sh' in agent)

rt = text('module/src/rdoc_realtime.c')
C_DIR = re.search(r'#define RDOC_LOG_DIR_DEFAULT \\\n\s*"([^"]+)"', rt).group(1)
check('C default log dir matches the shell constant', C_DIR == SHELL_DIR)
check('resolve_logdir() honours RDOC_LOG_DIR override', 'getenv("RDOC_LOG_DIR")' in rt)
daily_c = one('module/src/rdoc_realtime.c', r'(static void daily_line\(.*?\n\})')
check('daily_line() resolves the log dir', daily_c is not None and 'resolve_logdir(dir, sizeof(dir))' in daily_c)
check('daily_line() uses 0755 dir / 0644 file in the app dir',
      daily_c is not None and 'mkdir(dir, 0755)' in daily_c and ', 0644)' in daily_c)
check('daily_line() falls back to the legacy root-only dir at 0700/0600',
      daily_c is not None and '"%s/logs", data' in daily_c and 'mkdir(dir, 0700)' in daily_c
      and re.search(r'0600\)', daily_c))
tail_c = one('module/src/rdoc_realtime.c', r'(static char \*tail_runtime\(.*?\n\})')
check('tail_runtime() resolves the log dir with a legacy fallback',
      tail_c is not None and 'resolve_logdir' in tail_c and '"%s/logs/runtime-%s.log", data, day' in tail_c)

rdoc = text('module/bin/rdoc.sh')
check('rdoc.sh sources rdoc-logs.sh before its readers',
      rdoc.index('rdoc-logs.sh') < rdoc.index('rdoc-files.sh'))
check('cmd_log() merges a day split across the app dir and the fallback dir',
      'cat "$_cl_fallback" "$_cl_main"' in one('module/bin/rdoc.sh', r'(cmd_log\(\) \{.*?\n\})'))
check('overview and status expose module.log_dir', rdoc.count('"log_dir":"$(json_escape "$LOG_DIR_VIEW")"') == 2)
check('about exposes module_details.log_dir', '"log_dir":"$(json_escape "$LOG_DIR_VIEW")"' in text('module/bin/rdoc-about.sh'))
check('diagnostics bundle tails both the resolved dir and the fallback',
      '_diag_main=$(log_dir)' in text('module/bin/rdoc-files.sh') and '_diag_dir in "$_diag_main" "$DATADIR/logs"' in text('module/bin/rdoc-files.sh'))

writers = ''
for rel in ('module/bin/rdoc.sh', 'module/bin/rdoc-agent.sh', 'module/bin/rdoc-maintenance.sh',
            'module/bin/rdoc-files.sh', 'module/bin/rdoc.sh'):
    writers += text(rel)
check('no script appends to $DATADIR/logs directly (only rdoc-logs.sh may)',
      re.search(r'>>\s*"\$DATADIR/logs', writers.replace('logs stay in $DATADIR/logs', '')) is None)

mc = text('app/android/app/src/main/kotlin/com/rdcparasite/console/ModuleChannel.kt')
check('openCaptureFolder delegates to the extracted browseDirectory',
      'private fun openCaptureFolder(path: String) {\n        browseDirectory(' in mc)
check('logsFolder() builds Android/media/<pkg>/files/logs',
      '"Android/media/${activity.packageName}/files"' in mc and 'File(base, "logs")' in mc)
check('openLogFolder() refuses to browse a not-yet-created dir',
      'dir.isDirectory' in mc and 'throw IllegalStateException' in one(
          'app/android/app/src/main/kotlin/com/rdcparasite/console/ModuleChannel.kt',
          r'private fun openLogFolder\(\) \{(.*?)\n    \}'))
check('openLogFolder method-channel handler reports the directory on failure',
      '"openLogFolder" -> try {' in mc and 'mapOf("directory" to logsFolder().absolutePath)' in mc)

check('Bridge exposes openLogFolder', "invokeMethod('openLogFolder')" in text('app/lib/parasite.dart'))
pages = text('app/lib/pages.dart')
check('LogPage header has the folder button',
      'l10n.logOpenFolder' in pages and arb_value('zh', 'logOpenFolder') == '日志文件夹')
check('_openLogFolder surfaces the directory via the clipboard SnackBar',
      '_openLogFolder' in pages and "['directory']" in pages
      and 'l10n.capturesCopyDirectoryPath' in pages
      and arb_value('zh', 'capturesCopyDirectoryPath') == '复制目录路径')
check('about page shows the log dir row',
      "l10n.aboutFieldLogDir: text(module['log_dir'])" in text('app/lib/about_info.dart')
      and arb_value('zh', 'aboutFieldLogDir') == '日志目录')

check('module.prop is v0.13.0 / code 14',
      'version=v0.13.0\nversionCode=14' in text('module/module.prop'))
check('pubspec is 0.7.1+8', 'version: 0.7.1+8' in text('app/pubspec.yaml'))
check('REALTIME_CONTROL.md documents the log location',
      'files/logs' in text('docs/reference/REALTIME_CONTROL.md'))
api4 = text('docs/reference/API_4.md')
check('API_4.md documents log_dir', 'log_dir' in api4)

failed = [name for name, ok in CHECKS if not ok]
for name, ok in CHECKS:
    print(('PASS' if ok else 'FAIL'), name)
print('%d/%d checks passed' % (len(CHECKS) - len(failed), len(CHECKS)))
sys.exit(1 if failed else 0)
