#!/bin/bash
# Summarize RenderDoc VK layer state from a device logcat dump.
# usage: vkcheck.sh [logfile]      (default: ../local/verify_run.log)
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG="${1:-$HERE/../local/verify_run.log}"

if [ ! -f "$LOG" ]; then echo "no log at $LOG"; exit 1; fi

echo "=== 1) 注入判定 (VKINJECT) ==="
echo "    [正常只有 injecting/already enabled 一行；其余 VKINJECT: skip 探针默认已注释，"
echo "     需要逐条原因时 grep -rn NTE-DIAG 取消注释后重编译]"
grep -a "VKINJECT" "$LOG" | head -25

echo
echo "=== 2) 层是否被 loader 发现/加载 ==="
grep -aE "added global layer|added layer|VK_LAYER_RENDERDOC" "$LOG" | head -10

echo
echo "=== 3) 层是否初始化出渲染实例 (CreateDevice) ==="
grep -a "Initialised capture layer" "$LOG" | head -10

echo
echo "=== 4) present / overlay ==="
echo "    [VKPRESENT 探针默认已注释；overlay 是画面上的字，日志里没有，只能肉眼确认]"
echo "    [present 是否走通看第 5 段：有 Starting/Finished capture 就说明 present 链通了]"

echo
echo "=== 4b) 守卫活动（帧生成陈旧句柄路径）==="
echo "    [出现 skipping / dropping / wrong pool 说明又有模块拿陈旧句柄来销毁：不崩但泄漏，"
echo "     见源码 TODO(NTE-FRAMEGEN-STALE-HANDLE)]"
grep -aE "not one of our wrapped objects|dropping implausible handle|wrong pool" "$LOG" | head -10

echo
echo "=== 5) 捕获触发与结果 ==="
grep -aiE "Starting capture|Finished capture|Written to disk|Captured Vulkan frame|Finishing write to section|Compressed from|NewCapture|CAPTURE_DONE" "$LOG" | head -20

echo
echo "=== 6) target control 端口/ident ==="
grep -a "target control" "$LOG" | head -5

echo
echo "=== 7) 致命信号 / 崩溃 ==="
grep -aE "Fatal signal|SIGSEGV|SIGILL|SIGABRT|signal 11|signal 4" "$LOG" | head -10

echo
echo "=== 8) 日志时间范围 ==="
head -1 "$LOG" | cut -c1-30; tail -1 "$LOG" | cut -c1-30

echo
echo "=== 9) 设备上 RenderDoc 内部日志（层自己的文件日志）==="
RDOC_DIR="/sdcard/Android/media/com.hottagames.yh.laohu/files/RenderDoc"
LATEST=$(MSYS_NO_PATHCONV=1 adb shell "su -c 'ls -t $RDOC_DIR/RenderDoc_app_*.log 2>/dev/null | head -1'" | tr -d '\r')
if [ -n "$LATEST" ]; then
  echo "    file: $LATEST"
  MSYS_NO_PATHCONV=1 adb shell "su -c 'grep -aE \"Initialised capture layer|Listening for target control|VKINJECT|Starting capture|Finished capture|Written to disk|Captured Vulkan frame|Compressed from|not one of our wrapped objects\" $LATEST | tail -20'"
else
  echo "    (no RenderDoc_app_*.log found)"
fi

echo
echo "=== 10) 设备上 .rdc 产物 ==="
MSYS_NO_PATHCONV=1 adb shell "su -c 'ls -la $RDOC_DIR/*.rdc 2>/dev/null | tail -5'"
