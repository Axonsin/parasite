# Per-application launch profiles. Values are plain text, never shell code.
launch_component() {
  [ -n "$2" ] || return 0
  case "$2" in *[!a-zA-Z0-9_./\$]*) return 1 ;; esac
  case "$2" in
    */*) [ "${2%%/*}" = "$1" ] || return 1; _lc_class=${2#*/} ;;
    *) _lc_class=$2 ;;
  esac
  case "$_lc_class" in ''|.|*/*|*..*) return 1 ;; esac
  printf '%s/%s\n' "$1" "$_lc_class"
}

launch_override() {
  if [ -f "$DATADIR/launch/$1" ]; then
    head -1 "$DATADIR/launch/$1"
  elif [ ! -f "$DATADIR/launch/.migrated" ] && [ "$1" = "$ACTIVE_TARGET" ]; then
    launch_component "$1" "$LAUNCH_ACTIVITY"
  fi
}

# Called only under operation.lock, before any target/config mutation. Also run by installer.
launch_migrate() {
  [ ! -f "$DATADIR/launch/.migrated" ] || return 0
  mkdir -p "$DATADIR/launch" || return 1
  if [ -n "$LAUNCH_ACTIVITY" ]; then
    printf '%s\n' "$LAUNCH_ACTIVITY" > "$DATADIR/launch/.legacy-activity" || return 1
    printf '%s\n' "$ACTIVE_TARGET" > "$DATADIR/launch/.legacy-target" || return 1
    if _lm_value=$(launch_component "$ACTIVE_TARGET" "$LAUNCH_ACTIVITY"); then
      if [ ! -f "$DATADIR/launch/$ACTIVE_TARGET" ]; then
        printf '%s\n' "$_lm_value" > "$DATADIR/launch/$ACTIVE_TARGET.tmp" &&
          mv "$DATADIR/launch/$ACTIVE_TARGET.tmp" "$DATADIR/launch/$ACTIVE_TARGET" || return 1
      fi
    else
      printf '%s\n' '旧启动 Activity 与当前目标不匹配或格式无效，已备份；请重新确认。' > "$DATADIR/launch/.warning"
    fi
  fi
  touch "$DATADIR/launch/.migrated"
}

launch_default() {
  _ld_value=$(cmd package resolve-activity --brief -c android.intent.category.LAUNCHER "$1" 2>/dev/null |
    tr -d '\r' | tail -1)
  case "$_ld_value" in "$1/"*) launch_component "$1" "$_ld_value" ;; *) return 1 ;; esac
}

cmd_launch_info() {
  _li_pkg=${1:-$ACTIVE_TARGET}
  valid_package "$_li_pkg" || return 1
  case " $TARGETS " in *" $_li_pkg "*) ;; *) echo 'target not configured'; return 1 ;; esac
  _li_default=$(launch_default "$_li_pkg")
  _li_override=$(launch_override "$_li_pkg")
  _li_warning=''
  if [ -f "$DATADIR/launch/.warning" ] &&
     [ "$(cat "$DATADIR/launch/.legacy-target")" = "$_li_pkg" ]; then
    _li_warning=$(cat "$DATADIR/launch/.warning")
  elif [ ! -f "$DATADIR/launch/.migrated" ] && [ "$_li_pkg" = "$ACTIVE_TARGET" ]; then
    launch_component "$_li_pkg" "$LAUNCH_ACTIVITY" >/dev/null ||
      _li_warning='旧启动 Activity 与当前目标不匹配或格式无效，请重新确认。'
  fi
  printf '{"package":"%s","default_activity":"%s","override_activity":"%s","effective_activity":"%s","warning":"%s","extra_arguments":"%s","extra_arguments_supported":true,"extra_arguments_toggle_supported":true,"extra_arguments_enabled":%s}\n' \
    "$_li_pkg" "$(json_escape "$_li_default")" "$(json_escape "$_li_override")" \
    "$(json_escape "${_li_override:-$_li_default}")" "$(json_escape "$_li_warning")" \
    "$(json_escape "$(launch_extras "$_li_pkg")")" "$(launch_extras_enabled "$_li_pkg")"
}

cmd_launch_set() {
  [ "$#" -eq 2 ] || [ "$#" -eq 3 ] || [ "$#" -eq 4 ] || { echo 'usage: launch-set <package> <activity-or-empty> [extra-arguments] [0|1]'; return 1; }
  _ls_pkg=$1
  valid_package "$_ls_pkg" || return 1
  case " $TARGETS " in *" $_ls_pkg "*) ;; *) echo 'target not configured'; return 1 ;; esac
  _ls_value=$(launch_component "$_ls_pkg" "$2") || {
    echo '启动 Activity 格式无效或组件包名与目标不匹配'; return 1;
  }
  _ls_extras=$(launch_extras "$_ls_pkg")
  [ "$#" -lt 3 ] || _ls_extras=$3
  _ls_enabled=$(launch_extras_enabled "$_ls_pkg")
  [ "$#" -lt 4 ] || _ls_enabled=$4
  case "$_ls_enabled" in 0|1) ;; *) echo 'enabled must be 0|1'; return 1 ;; esac
  case "$_ls_extras" in *'
'*) echo '启动参数必须写在同一行'; return 1 ;; esac
  # A sentinel preserves trailing empty quoted arguments through command substitution.
  _ls_tokens=$(launch_tokens "$_ls_extras" && printf '.sentinel\n') || {
    echo '启动参数引号未闭合或格式无效'; return 1;
  }
  printf '%s\n' "$_ls_tokens" | sed '$d' | launch_validate_tokens || return 1
  mkdir -p "$DATADIR/launch" || return 1
  printf '%s\n%s\n%s\n' "$_ls_value" "$_ls_extras" "$_ls_enabled" > "$DATADIR/launch/$_ls_pkg.tmp" &&
    mv "$DATADIR/launch/$_ls_pkg.tmp" "$DATADIR/launch/$_ls_pkg" || return 1
  if [ "$(cat "$DATADIR/launch/.legacy-target" 2>/dev/null)" = "$_ls_pkg" ]; then
    rm -f "$DATADIR/launch/.warning"
  fi
  echo "$_ls_pkg: launch_activity=$_ls_value"
}

# Existing profiles without an explicit opt-in are disabled by default.
launch_extras_enabled() {
  if [ "$(sed -n '3p' "$DATADIR/launch/$1" 2>/dev/null)" = 1 ]; then echo 1; else echo 0; fi
}

launch_extras() { sed -n '2p' "$DATADIR/launch/$1" 2>/dev/null; }

# Tokenize quoted am arguments as data. Never eval or execute the supplied text.
launch_tokens() {
  printf '%s' "$1" | awk '
    BEGIN { quote=""; token=""; started=0; escape=0; count=0 }
    function emit() { if(started) { print token; count++; token=""; started=0 } }
    NR > 1 { bad=1; exit }
    {
      if(length($0)>8192 || index($0,"\r")) { bad=1; exit }
      for(i=1;i<=length($0);i++) {
        c=substr($0,i,1)
        if(escape) { token=token c; escape=0; started=1; continue }
        if(c=="\\" && quote!="\047") { escape=1; started=1; continue }
        if(quote!="") {
          if(c==quote) quote=""; else token=token c
          continue
        }
        if(c=="\047" || c=="\042") { quote=c; started=1; continue }
        if(c==" " || c=="\t") { emit(); continue }
        token=token c; started=1
      }
      emit()
    }
    END { if(bad || quote!="" || escape || count>256) exit 1 }
  '
}

launch_validate_tokens() {
  _lv_need=0
  while IFS= read -r _lv_arg; do
    if [ "$_lv_need" -gt 0 ]; then _lv_need=$((_lv_need - 1)); continue; fi
    case "$_lv_arg" in
      -a|-d|-t|-c|-f|--esn) _lv_need=1 ;;
      -e|--es|--ez|--ei|--el|--ef|--eu|--ecn|--eia|--eial|--ela|--elal|--efa|--efal|--esa|--esal) _lv_need=2 ;;
      -W|-S|--activity-clear-top|--activity-clear-task|--activity-new-task|--activity-single-top|--activity-no-history|--activity-multiple-task|--activity-no-animation|--activity-reorder-to-front|--activity-exclude-from-recents|--activity-task-on-home|--activity-reset-task-if-needed|--activity-forward-result|--activity-previous-is-top|--activity-brought-to-front|--activity-launched-from-history|--activity-clear-when-task-reset|--grant-read-uri-permission|--grant-write-uri-permission|--grant-persistable-uri-permission|--grant-prefix-uri-permission|--include-stopped-packages|--exclude-stopped-packages|--debug-log-resolution) ;;
      *) echo "不支持的启动参数：${_lv_arg}（不能覆盖目标组件或用户）" >&2; return 1 ;;
    esac
  done
  [ "$_lv_need" -eq 0 ] || { echo '启动参数缺少值' >&2; return 1; }
}

launch_with_extras() {
  _le_tokens=$(launch_tokens "$2" && printf '\001') || { echo '启动参数引号未闭合或格式无效'; return 1; }
  _le_tokens=${_le_tokens%?}
  # An empty string has no arguments. Keep empty quoted values inside nonempty token lists.
  set -- -n "$1"
  if [ -n "$_le_tokens" ]; then
    printf '%s' "$_le_tokens" | launch_validate_tokens || return 1
    # Remove the tokenizer final newline; the here-document supplies exactly one.
    _le_tokens=${_le_tokens%'
'}
    while IFS= read -r _le_arg; do set -- "$@" "$_le_arg"; done <<EOF_TOKENS
$_le_tokens
EOF_TOKENS
  fi
  am start "$@"
}
