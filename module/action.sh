#!/system/bin/sh
# KernelSU action menu. The input reader is killed as soon as a key is selected.
MODDIR=${0%/*}
selected=0
echo 'RDC Parasite · 音量+切换，音量-确认，30秒无操作退出'
while :; do
  case "$selected" in
    0) label='启动 root 代理' ;;
    1) label='停止 root 代理' ;;
    2) label='武装当前目标' ;;
    3) label='解除武装' ;;
  esac
  echo "> $label"
  key=$(timeout 30 sh -c '
    fifo=/data/local/tmp/parasite-keys-$$
    mkfifo "$fifo" || exit 1
    getevent -ql > "$fifo" & reader=$!
    trap '\''kill "$reader" 2>/dev/null; rm -f "$fifo"'\'' EXIT
    trap '\''exit 0'\'' TERM INT
    while read -r line; do
      case "$line" in
        *KEY_VOLUMEUP*DOWN*) echo up; break ;;
        *KEY_VOLUMEDOWN*DOWN*) echo down; break ;;
      esac
    done < "$fifo"
  ')
  case "$key" in
    up) selected=$(((selected + 1) % 4)) ;;
    down)
      case "$selected" in
        0) exec sh "$MODDIR/bin/rdoc.sh" agent start ;;
        1) exec sh "$MODDIR/bin/rdoc.sh" agent stop ;;
        2) exec sh "$MODDIR/bin/rdoc.sh" arm ;;
        3) exec sh "$MODDIR/bin/rdoc.sh" disarm ;;
      esac ;;
    *) echo '未选择操作，已退出'; exit 0 ;;
  esac
done
